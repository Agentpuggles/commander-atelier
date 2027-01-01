package vc;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import forge.ImageKeys;
import forge.StaticData;
import forge.game.card.CardView;
import forge.item.PaperCard;
import forge.util.ImageUtil;

import javax.imageio.ImageIO;
import java.awt.*;
import java.awt.image.BufferedImage;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.time.Duration;
import java.util.ArrayList;
import java.util.Collection;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * Finds card pictures. Printed cards are looked up on Scryfall in batches of 75 before a game starts and
 * remembered on disk. Anything without a picture (tokens, offline play) gets a simple card drawn here.
 */
final class Images {
    private static final URI COLLECTION = URI.create("https://api.scryfall.com/cards/collection");
    private final Map<String, List<String>> known = new ConcurrentHashMap<>();
    private final Map<String, String[]> drawn = new ConcurrentHashMap<>();
    /** Pictures by short name: where they come from, and the download once it has started. */
    private final Map<String, String> sources = new ConcurrentHashMap<>();
    private final Map<String, Download> pictures = new ConcurrentHashMap<>();

    /** When a download failed. Every update names every card again, which must not mean trying again each time. */
    private final Map<String, Long> failed = new ConcurrentHashMap<>();

    /** Tokens that were looked up, found or not. */
    private final Set<String> asked = ConcurrentHashMap.newKeySet();

    /** Goes up each time a token's picture is found, so that a game knows to name it. */
    private volatile int found;

    private record Download(CompletableFuture<byte[]> done, AtomicBoolean started) {}

    private final ExecutorService wanted = pool(6);
    private final ExecutorService ahead = pool(4);
    private final Path cache;
    private final String base;
    private final HttpClient http = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(5)).build();

    Images(Path cache, String base) {
        this.cache = cache;
        this.base = base;
        try {
            if (Files.exists(cache)) {
                JsonObject saved = JsonParser.parseString(Files.readString(cache)).getAsJsonObject();
                for (var e : saved.entrySet()) {
                    var urls = new ArrayList<String>();
                    e.getValue().getAsJsonArray().forEach(u -> urls.add(u.getAsString()));
                    known.put(e.getKey(), urls);
                }
            }
        } catch (IOException | RuntimeException e) {
            System.err.println("Ignoring image cache: " + e.getMessage());
        }
    }

    private static ExecutorService pool(int threads) {
        return Executors.newFixedThreadPool(threads, r -> {
            var t = new Thread(r, "vc-pictures");
            t.setDaemon(true);
            return t;
        });
    }

    /**
     * Scryfall only answers programs that give their own name, and TTS loads pictures under Unity's default one.
     * So the pictures are fetched here, kept on disk, and passed on.
     */
    private String local(String source, ExecutorService pool) {
        String id = name(source);
        sources.put(id, source);
        Long since = failed.get(id);
        if (since != null && System.nanoTime() - since < 30_000_000_000L) return id;
        var d = pictures.computeIfAbsent(id, k -> new Download(new CompletableFuture<>(), new AtomicBoolean()));
        // Put in both queues if need be: a card on the table must not wait behind whole decks.
        if (!d.started.get()) pool.execute(() -> {
            if (d.started.compareAndSet(false, true)) d.done.complete(download(id, source));
        });
        return id;
    }

    private byte[] download(String id, String source) {
        Path file = cache.resolveSibling("pictures").resolve(id + ".jpg");
        try {
            if (Files.exists(file)) return Files.readAllBytes(file);
            var request = HttpRequest.newBuilder(URI.create(source)).timeout(Duration.ofSeconds(15))
                    .header("User-Agent", "VirtualCommander/0.1").header("Accept", "image/jpeg,image/*").build();
            var response = http.send(request, HttpResponse.BodyHandlers.ofByteArray());
            if (response.statusCode() != 200) throw new IOException("answer " + response.statusCode());
            Files.createDirectories(file.getParent());
            Path part = Files.createTempFile(file.getParent(), id, ".part");
            Files.write(part, response.body());
            Files.move(part, file, StandardCopyOption.REPLACE_EXISTING);
            return response.body();
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        } catch (IOException | RuntimeException e) {
            System.err.println("Picture " + source + ": " + e);
        }
        failed.put(id, System.nanoTime());
        pictures.remove(id); // try again when it is next asked for, but not at once
        return null;
    }

    /** Starts fetching these cards' pictures in the background, so they are there when the cards appear. */
    void fetchAhead(Collection<PaperCard> cards) {
        for (PaperCard card : cards)
            for (String source : known.getOrDefault(key(card), List.of())) local(source, ahead);
    }

    /** A downloaded picture, or null if it is not known or cannot be fetched. */
    byte[] picture(String id) {
        String source = sources.get(id);
        if (source == null) return null;
        local(source, wanted);
        var download = pictures.get(id);
        try {
            return download == null ? null : download.done.get(20, TimeUnit.SECONDS);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            return null;
        } catch (ExecutionException | TimeoutException e) {
            return null;
        }
    }

    private static String key(PaperCard card) {
        var edition = StaticData.instance().getEditions().get(card.getEdition());
        String set = edition == null || edition.getScryfallCode() == null ? card.getEdition() : edition.getScryfallCode();
        return set.toLowerCase() + "/" + card.getCollectorNumber();
    }

    /** Looks up every card that is not known yet. A failure only means drawn cards are used. */
    void prepare(Collection<PaperCard> cards) {
        look(cards.stream().map(Images::key).distinct().filter(k -> !known.containsKey(k)).toList());
    }

    /** The commanders' pictures by the id of the deck. They are only downloaded once somebody wants to see them. */
    Map<String, List<String>> covers(Map<String, List<PaperCard>> decks) {
        prepare(decks.values().stream().flatMap(List::stream).toList());
        var out = new LinkedHashMap<String, List<String>>();
        decks.forEach((id, cards) -> out.put(id, cards.stream().map(c -> known.get(key(c))).filter(Objects::nonNull).map(urls -> {
            String name = name(urls.get(0));
            sources.put(name, urls.get(0));
            return base + "/img/" + name + ".jpg";
        }).toList()));
        return out;
    }

    private static String name(String source) {
        return UUID.nameUUIDFromBytes(source.getBytes(StandardCharsets.UTF_8)).toString().replace("-", "");
    }

    private void look(List<String> keys) {
        try {
            for (int i = 0; i < keys.size(); i += 75) {
                if (i > 0) Thread.sleep(200);
                fetch(keys.subList(i, Math.min(i + 75, keys.size())));
            }
            if (!keys.isEmpty()) synchronized (known) {
                Files.createDirectories(cache.getParent());
                Files.writeString(cache, Json.GSON.toJson(known));
            }
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        } catch (IOException | RuntimeException e) {
            System.err.println("Card pictures unavailable: " + e);
        }
    }

    private void fetch(List<String> keys) throws IOException, InterruptedException {
        var ids = new JsonArray();
        for (String key : keys) {
            var id = new JsonObject();
            id.addProperty("set", key.substring(0, key.indexOf('/')));
            id.addProperty("collector_number", key.substring(key.indexOf('/') + 1));
            ids.add(id);
        }
        var body = new JsonObject();
        body.add("identifiers", ids);
        var request = HttpRequest.newBuilder(COLLECTION).timeout(Duration.ofSeconds(15))
                .header("User-Agent", "VirtualCommander/0.1").header("Accept", "application/json")
                .header("Content-Type", "application/json")
                .POST(HttpRequest.BodyPublishers.ofString(body.toString())).build();
        var response = http.send(request, HttpResponse.BodyHandlers.ofString());
        if (response.statusCode() != 200) throw new IOException("Scryfall answered " + response.statusCode());
        for (var element : JsonParser.parseString(response.body()).getAsJsonObject().getAsJsonArray("data")) {
            JsonObject card = element.getAsJsonObject();
            var urls = new ArrayList<String>();
            if (card.has("image_uris")) {
                urls.add(card.getAsJsonObject("image_uris").get("normal").getAsString());
            } else if (card.has("card_faces")) {
                for (var face : card.getAsJsonArray("card_faces")) {
                    if (face.getAsJsonObject().has("image_uris"))
                        urls.add(face.getAsJsonObject().getAsJsonObject("image_uris").get("normal").getAsString());
                }
            }
            if (!urls.isEmpty())
                known.put(card.get("set").getAsString() + "/" + card.get("collector_number").getAsString(), urls);
        }
    }

    /** The picture address for a card the player may see. */
    String url(CardView.CardStateView state, String name, String type, String text, String pt) {
        String imageKey = state.getTrackableImageKey();
        if (imageKey != null && imageKey.startsWith(ImageKeys.CARD_PREFIX)) {
            PaperCard paper = ImageUtil.getPaperCardFromImageKey(imageKey);
            List<String> urls = paper == null ? null : known.get(key(paper));
            if (urls != null) {
                boolean back = imageKey.endsWith(ImageKeys.BACKFACE_POSTFIX);
                String id = local(urls.get(back && urls.size() > 1 ? 1 : 0), wanted);
                drawn.putIfAbsent(id, new String[] {name, type, text, pt}); // shown if the download fails
                return base + "/img/" + id + ".jpg";
            }
        }
        if (imageKey != null && imageKey.startsWith(ImageKeys.TOKEN_PREFIX)) {
            String token = token(imageKey);
            List<String> urls = token == null ? null : known.get(token);
            if (urls != null) {
                String id = local(urls.get(0), wanted);
                drawn.putIfAbsent(id, new String[] {name, type, text, pt});
                return base + "/img/" + id + ".jpg";
            }
            // Which tokens a game will make is not known before. The game sends an update once it is found.
            if (token != null && asked.add(token)) ahead.execute(() -> {
                look(List.of(token));
                // Only one thread may count at a time, or a find could be lost.
                synchronized (asked) { if (known.containsKey(token)) found++; }
            });
        }
        String id = Integer.toHexString((name + "|" + type + "|" + text + "|" + pt).hashCode());
        drawn.putIfAbsent(id, new String[] {name, type, text, pt});
        return base + "/img/" + id + ".png";
    }

    /** Where a token is printed, in the same words as a card. Null when Forge does not say. */
    private static String token(String imageKey) {
        try {
            var paper = ImageUtil.getPaperTokenFromImageKey(imageKey);
            if (paper == null || paper.getCollectorNumber() == null || !paper.getCollectorNumber().matches("\\d+\\w?")) return null;
            var edition = StaticData.instance().getEditions().get(paper.getEdition());
            String set = edition == null ? null : edition.getTokensCode();
            return set == null || set.isEmpty() ? null : set.toLowerCase() + "/" + paper.getCollectorNumber();
        } catch (RuntimeException e) {
            return null; // then it is drawn
        }
    }

    int found() {
        return found;
    }

    byte[] draw(String id) throws IOException {
        String[] card = drawn.get(id);
        if (card == null) return null;
        var image = new BufferedImage(488, 680, BufferedImage.TYPE_INT_RGB);
        Graphics2D g = image.createGraphics();
        g.setRenderingHint(RenderingHints.KEY_ANTIALIASING, RenderingHints.VALUE_ANTIALIAS_ON);
        g.setRenderingHint(RenderingHints.KEY_TEXT_ANTIALIASING, RenderingHints.VALUE_TEXT_ANTIALIAS_ON);
        Color[] look = look(card[1]);
        g.setColor(new Color(18, 16, 15));
        g.fillRect(0, 0, 488, 680);
        g.setPaint(new GradientPaint(0, 20, look[0].brighter(), 0, 660, look[0].darker()));
        g.fillRoundRect(20, 20, 448, 640, 22, 22);
        // A window in the colour of its kind, where a printed card has its picture.
        g.setPaint(new RadialGradientPaint(244, 210, 250, new float[] {0f, 1f}, new Color[] {look[1], look[0].darker().darker()}));
        g.fillRect(38, 92, 412, 262);
        g.setColor(new Color(255, 255, 255, 38));
        g.setClip(38, 92, 412, 262);
        for (int i = 0; i < 6; i++) g.drawOval(204 - i * 34, 183 - i * 34, 80 + i * 68, 80 + i * 68);
        g.setClip(null);
        String letter = card[0].isEmpty() ? "?" : card[0].substring(0, 1).toUpperCase();
        g.setFont(new Font(Font.SERIF, Font.BOLD, 190));
        g.setColor(new Color(255, 255, 255, 120));
        g.drawString(letter, 244 - g.getFontMetrics().stringWidth(letter) / 2, 288);
        g.setColor(new Color(236, 229, 212));
        g.fillRoundRect(32, 32, 424, 54, 14, 14);
        g.fillRoundRect(32, 360, 424, 46, 14, 14);
        g.fillRect(38, 412, 412, 234);
        g.setColor(new Color(30, 25, 20));
        fit(g, card[0], Font.BOLD, 32, 46, 70, 396);
        fit(g, card[1], Font.PLAIN, 25, 46, 391, 396);
        int size = card[2].length() > 260 ? 19 : card[2].length() > 150 ? 22 : 26;
        wrap(g, card[2], new Font(Font.SERIF, Font.PLAIN, size), 50, 412 + size + 8, 388);
        if (!card[3].isEmpty()) {
            g.setFont(new Font(Font.SERIF, Font.BOLD, 40));
            int wide = Math.max(92, g.getFontMetrics().stringWidth(card[3]) + 30);
            g.setColor(look[0].darker());
            g.fillRoundRect(462 - wide, 596, wide, 60, 18, 18);
            g.setColor(new Color(236, 229, 212));
            g.fillRoundRect(466 - wide, 600, wide - 8, 52, 14, 14);
            g.setColor(new Color(30, 25, 20));
            g.drawString(card[3], 462 - wide / 2 - g.getFontMetrics().stringWidth(card[3]) / 2, 641);
        }
        g.dispose();
        var out = new ByteArrayOutputStream();
        ImageIO.write(image, "png", out);
        return out.toByteArray();
    }

    /** Frame and light by the kind of card. */
    private static Color[] look(String type) {
        if (type.contains("Land")) return new Color[] {new Color(112, 88, 62), new Color(196, 160, 112)};
        if (type.contains("Creature")) return new Color[] {new Color(78, 104, 78), new Color(158, 190, 142)};
        if (type.contains("Artifact")) return new Color[] {new Color(104, 112, 122), new Color(190, 202, 212)};
        if (type.contains("Enchantment")) return new Color[] {new Color(118, 88, 134), new Color(204, 170, 214)};
        return new Color[] {new Color(74, 92, 128), new Color(150, 176, 214)};
    }

    /** One line, smaller when it is long. */
    private static void fit(Graphics2D g, String text, int style, int size, int x, int y, int width) {
        g.setFont(new Font(Font.SERIF, style, size));
        while (size > 13 && g.getFontMetrics().stringWidth(text) > width) g.setFont(new Font(Font.SERIF, style, --size));
        g.drawString(text, x, y);
    }

    private static int wrap(Graphics2D g, String text, Font font, int x, int y, int width) {
        g.setFont(font);
        var metrics = g.getFontMetrics();
        for (String paragraph : text.split("\n")) {
            var line = new StringBuilder();
            for (String word : paragraph.split(" ")) {
                if (line.length() > 0 && metrics.stringWidth(line + " " + word) > width) {
                    if (y < 640) g.drawString(line.toString(), x, y);
                    y += metrics.getHeight();
                    line.setLength(0);
                }
                line.append(line.length() == 0 ? "" : " ").append(word);
            }
            if (y < 640) g.drawString(line.toString(), x, y);
            y += metrics.getHeight();
        }
        return y;
    }
}
