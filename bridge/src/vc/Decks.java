package vc;

import forge.deck.Deck;
import forge.deck.io.DeckSerializer;
import forge.card.MagicColor;
import forge.item.PaperCard;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;
import java.util.TreeMap;
import java.util.stream.Collectors;

/** Decks the players can choose: your own (.dck, or a decklist in .txt) first, then Forge's Commander precons. */
final class Decks {
    record Entry(String id, String name, String commander, boolean own, Deck deck) {}

    private final Path own;
    private final Map<String, Entry> precons = new TreeMap<>(String.CASE_INSENSITIVE_ORDER);
    private volatile Map<String, Entry> entries = precons;
    /** Files in your own folder that cannot be played, and why. */
    volatile List<String> rejected = List.of();
    private final Random random = new Random();

    Decks(Path own, Path precons) {
        this.own = own;
        load(precons, false, this.precons, new ArrayList<>());
        refresh();
    }

    /** Looks at your own folder again, so new files work without a restart. */
    synchronized void refresh() {
        Map<String, Entry> all = new TreeMap<>(precons);
        List<String> problems = new ArrayList<>();
        load(own, true, all, problems);
        entries = all;
        rejected = List.copyOf(problems);
    }

    /** Adds a pasted decklist to your own folder. A deck it replaces is kept in "replaced". */
    synchronized Map<String, Object> add(String text, String name, String commander) throws IOException {
        Lists.Result read = Lists.read(text, name, commander);
        if (read.problem() != null) return Map.of("ok", false, "error", read.problem(), "notes", read.notes());
        String file = read.name().replaceAll("[^\\p{L}\\p{N} ,'()+&-]", "").replaceAll("\\s+", " ").trim();
        if (file.length() > 60) file = file.substring(0, 60).trim();
        if (file.isEmpty()) file = "My deck";
        Files.createDirectories(own);
        List<String> notes = new ArrayList<>(read.notes());
        for (String ending : List.of(".dck", ".txt")) {
            Path old = own.resolve(file + ending);
            if (!Files.exists(old)) continue;
            Path kept = own.resolve("replaced");
            Files.createDirectories(kept);
            Files.move(old, kept.resolve(file + "-" + System.currentTimeMillis() + ending));
            notes.add("it replaced your earlier deck with this name");
        }
        DeckSerializer.writeDeck(read.deck(), own.resolve(file + ".dck").toFile());
        // Read back what was saved, so what is offered is what is on disk.
        List<String> problems = new ArrayList<>();
        Map<String, Entry> all = new TreeMap<>(entries);
        all.remove("own:" + file);
        read(own.resolve(file + ".dck"), true, all, problems);
        entries = all;
        Entry entry = all.get("own:" + file);
        if (entry == null) return Map.of("ok", false, "error", "The deck was saved but could not be read back: " + String.join("; ", problems), "notes", notes);
        return Map.of("ok", true, "id", entry.id(), "name", entry.name(), "commander", entry.commander(),
                "cards", entry.deck().getMain().countAll() + entry.deck().getCommanders().size(), "notes", notes);
    }

    private static void load(Path folder, boolean own, Map<String, Entry> into, List<String> problems) {
        if (!Files.isDirectory(folder)) return;
        try (var files = Files.list(folder)) {
            files.filter(Files::isRegularFile).sorted().forEach(file -> read(file, own, into, problems));
        } catch (IOException e) {
            problems.add(folder + ": " + e.getMessage());
        }
    }

    private static void read(Path file, boolean own, Map<String, Entry> into, List<String> problems) {
        String full = file.getFileName().toString();
        boolean list = own && full.toLowerCase().endsWith(".txt") && !full.equalsIgnoreCase("README.txt");
        if (!list && !full.toLowerCase().endsWith(".dck")) return;
        String name = full.replaceFirst("(?i)\\.(dck|txt)$", "");
        try {
            Deck deck;
            String problem;
            if (list) {
                Lists.Result read = Lists.read(Files.readString(file), name, null);
                deck = read.deck();
                problem = read.problem();
            } else {
                deck = DeckSerializer.fromFile(file.toFile());
                problem = deck == null ? "not a Forge deck file" : Lists.problem(deck);
            }
            if (problem != null) {
                problems.add(full + ": " + problem);
                return;
            }
            String id = (own ? "own:" : "precon:") + name;
            into.put(id, new Entry(id, name, commander(deck), own, deck));
        } catch (IOException | RuntimeException e) {
            problems.add(full + ": " + e.getMessage());
        }
    }

    private static String commander(Deck deck) {
        return deck.getCommanders().stream().map(c -> c.getName()).collect(Collectors.joining(" + "));
    }

    /** A deck that is in no folder: from a saved game, or sent by a friend. */
    static Entry entry(String name, Deck deck) {
        return new Entry("", name, commander(deck), false, deck);
    }

    /**
     * Reads a deck a friend sent, with the same rules as one of your own. It stays in memory, and one is read at a time:
     * the work grows with the text, which anybody can send.
     */
    static Lists.Result sent(String text, String name, String commander) {
        if (text.length() > 20_000 || text.lines().count() > 400 || text.lines().anyMatch(l -> l.length() > 200))
            return new Lists.Result(null, null, List.of(), "That is too long for a deck.");
        synchronized (SENDING) {
            Lists.Result read = Lists.read(text.replaceAll("[\\p{C}&&[^\n\r\t]]", ""), plain(name), plain(commander));
            if (read.problem() != null) return new Lists.Result(null, null, read.notes(), read.problem());
            String shown = plain(read.name());
            read.deck().setName(shown);
            return new Lists.Result(read.deck(), shown, read.notes(), null);
        }
    }

    private static final Object SENDING = new Object();

    private static String plain(String name) {
        String clean = name.replaceAll("\\p{C}", " ").replaceAll("\\s+", " ").strip();
        return clean.length() > 60 ? clean.substring(0, 60).strip() : clean;
    }

    /** The ready-made decks only, for friends: what the host has in their own folder is the host's business. */
    List<Map<String, Object>> readyMade() {
        return list(precons);
    }

    /** A ready-made deck by id, or a random one. */
    Entry pickReadyMade(String id) {
        return pick(id, precons);
    }

    List<Map<String, Object>> list() {
        return list(entries);
    }

    private static List<Map<String, Object>> list(Map<String, Entry> entries) {
        return entries.values().stream().map(Decks::about).toList();
    }

    /** What is worth knowing before you choose a deck: its colours, and how it is made up. */
    private static Map<String, Object> about(Entry e) {
        var m = new LinkedHashMap<String, Object>();
        m.put("id", e.id());
        m.put("name", e.name());
        m.put("commander", e.commander());
        m.put("own", e.own());
        int creatures = 0, lands = 0, others = 0, cost = 0;
        int[] curve = new int[8];
        for (var entry : e.deck().getMain()) {
            var rules = entry.getKey().getRules();
            int n = entry.getValue();
            if (rules.getType().isLand()) {
                lands += n;
                continue;
            }
            if (rules.getType().isCreature()) creatures += n;
            else others += n;
            int value = rules.getManaCost().getCMC();
            cost += n * value;
            curve[Math.min(7, value)] += n;
        }
        var colors = new StringBuilder();
        for (byte color : MagicColor.WUBRG)
            if (e.deck().getCommanders().stream().anyMatch(c -> c.getRules().getColorIdentity().hasAnyColor(color))) colors.append(MagicColor.toShortString(color));
        m.put("colors", colors.toString());
        m.put("creatures", creatures);
        m.put("lands", lands);
        m.put("others", others);
        m.put("curve", curve);
        m.put("average", creatures + others == 0 ? 0 : Math.round(10.0 * cost / (creatures + others)) / 10.0);
        return m;
    }

    /** Every deck's commanders, by the id of the deck. */
    Map<String, List<PaperCard>> commanders() {
        var out = new LinkedHashMap<String, List<PaperCard>>();
        entries.values().forEach(e -> out.put(e.id(), e.deck().getCommanders()));
        return out;
    }

    /** Finds a deck by id, or a random one for null, "" or "random". */
    Entry pick(String id) {
        return pick(id, entries);
    }

    private Entry pick(String id, Map<String, Entry> entries) {
        if (id == null || id.isEmpty() || id.equals("random")) {
            var all = new ArrayList<>(entries.values());
            return all.get(random.nextInt(all.size()));
        }
        Entry entry = entries.get(id);
        if (entry == null) throw new IllegalArgumentException("Unknown deck: " + id);
        return entry;
    }
}
