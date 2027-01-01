package vc;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import forge.GuiDesktop;
import forge.gui.GuiBase;
import forge.localinstance.properties.ForgePreferences.FPref;
import forge.model.FModel;

import java.io.IOException;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.Executors;

/** The local server between the table and Forge. Listens on this computer only; friends have a {@link Door} of their own. */
public final class Main {
    private static Decks decks;
    private static Images images;
    private static volatile Match match;
    private static volatile Lobby lobby;
    private static int friendsPort;

    public static void main(String[] args) throws Exception {
        int port = Integer.getInteger("vc.port", 36750);
        // Started by the game itself: stop together with it, also when it crashes.
        Long parent = Long.getLong("vc.parent");
        if (parent != null) ProcessHandle.of(parent).ifPresentOrElse(p -> p.onExit().thenRun(() -> Runtime.getRuntime().halt(0)), () -> System.exit(0));
        friendsPort = Integer.parseInt(System.getProperty("vc.friends", System.getenv().getOrDefault("VC_FRIENDS_PORT", "36777")));
        Path home = Path.of(System.getProperty("vc.home")).toAbsolutePath();
        GuiBase.setInterface(new GuiDesktop());
        FModel.initialize(null, prefs -> {
            prefs.setPref(FPref.LOAD_CARD_SCRIPTS_LAZILY, false);
            prefs.setPref(FPref.UI_LANGUAGE, "en-US");
            prefs.setPref(FPref.PLAYER_NAME, "You");
            prefs.setPref(FPref.UI_RECORD_REPLAYS, false);
            prefs.setPref(FPref.UI_ENABLE_SOUNDS, false);
            prefs.setPref(FPref.UI_ENABLE_MUSIC, false);
            prefs.setPref(FPref.UI_SHOW_ACTIONABLE_HIGHLIGHTS, true);
            prefs.setPref(FPref.YIELD_AUTO_PASS_NO_ACTIONS, true);
            return null;
        });
        decks = new Decks(Path.of(System.getProperty("vc.decks", home.resolve("decks").toString())).toAbsolutePath(), Path.of("res/quest/commanderprecons"));
        decks.rejected.forEach(r -> System.out.println("Deck not usable - " + r));
        images = new Images(home.resolve(".runtime/images.json"), "http://127.0.0.1:" + port);

        var server = HttpServer.create(new InetSocketAddress(InetAddress.getByName("127.0.0.1"), port), 64);
        server.setExecutor(Executors.newCachedThreadPool());
        server.createContext("/", Main::handle);
        server.start();
        System.out.println("Virtual Commander is ready on port " + port + " with " + decks.list().size() + " decks.");
    }

    private static void handle(HttpExchange x) throws IOException {
        try (x) {
            // Web pages must not be able to drive the game: they send an Origin, TTS does not.
            String host = x.getRequestHeaders().getFirst("Host");
            if (x.getRequestHeaders().containsKey("Origin") || host == null
                    || !(host.startsWith("127.0.0.1:") || host.startsWith("localhost:"))) {
                reply(x, 403, Map.of("error", "Local use only"));
                return;
            }
            String path = x.getRequestURI().getPath();
            try {
                if (path.startsWith("/img/")) {
                    String id = path.substring(5).replaceFirst("\\.(png|jpg)$", "");
                    byte[] photo = images.picture(id);
                    byte[] picture = photo != null ? photo : images.draw(id);
                    System.out.println("Picture " + id + " for " + x.getRequestHeaders().getFirst("User-Agent") + ": "
                            + (picture == null ? "unknown" : picture.length + (photo == null ? " bytes, drawn" : " bytes")));
                    if (picture == null) reply(x, 404, Map.of("error", "No such picture"));
                    else send(x, 200, photo != null ? "image/jpeg" : "image/png", picture);
                    return;
                }
                switch (path) {
                    case "/v1/hello" -> {
                        var saved = Save.summary();
                        reply(x, 200, Map.of("ok", true, "app", "virtual-commander", "version", Lobby.VERSION, "release", Lobby.RELEASE,
                                "game", match == null ? "" : match.id, "last", Settings.all(), "saved", saved == null ? Map.of() : saved));
                    }
                    case "/v1/decks" -> {
                        decks.refresh();
                        reply(x, 200, Map.of("decks", decks.list(), "rejected", decks.rejected));
                    }
                    // Only asked for when somebody looks at the decks: it may have to look the commanders up first.
                    case "/v1/covers" -> reply(x, 200, Map.of("covers", images.covers(decks.commanders())));
                    case "/v1/deck" -> {
                        JsonObject r = body(x);
                        reply(x, 200, decks.add(Json.str(r, "text", ""), Json.str(r, "name", ""), Json.str(r, "commander", "")));
                    }
                    case "/v1/session" -> startGame(x);
                    case "/v1/events" -> events(x);
                    case "/v1/intent" -> {
                        Match m = match;
                        if (m == null) reply(x, 409, Map.of("ok", false, "error", "No game is running"));
                        else reply(x, 200, m.host().intent(body(x)));
                    }
                    case "/v1/lobby" -> {
                        Lobby l = lobby;
                        var q = query(x);
                        if (l == null) reply(x, 200, Map.of("open", false, "v", 0));
                        else reply(x, 200, l.look(Long.parseLong(q.getOrDefault("after", "0")), Math.min(30, Double.parseDouble(q.getOrDefault("hold", "20"))), null));
                    }
                    case "/v1/lobby/open", "/v1/lobby/start", "/v1/lobby/kick", "/v1/lobby/seat", "/v1/lobby/close", "/v1/lobby/me", "/v1/say", "/v1/arrange" -> {
                        if (x.getRequestMethod().equals("POST")) reply(x, 200, host(path, body(x)));
                        else reply(x, 405, Map.of("ok", false, "error", "Use POST"));
                    }
                    default -> reply(x, 404, Map.of("error", "Not found"));
                }
            } catch (Refusal e) {
                reply(x, e.code, e.why == null ? Map.of("ok", false, "error", e.getMessage()) : Map.of("ok", false, "error", e.getMessage(), "why", e.why));
            } catch (IllegalArgumentException | IllegalStateException e) {
                reply(x, 400, Map.of("ok", false, "error", String.valueOf(e.getMessage())));
            } catch (RuntimeException | InterruptedException e) {
                e.printStackTrace();
                reply(x, 500, Map.of("ok", false, "error", String.valueOf(e)));
            }
        }
    }

    /** What the host does with the lobby. Not more than one of these at a time, but looking at it never has to wait. */
    private static Object host(String path, JsonObject r) throws IOException {
        Lobby l = lobby;
        Match m = match;
        switch (path) {
            case "/v1/say" -> {
                if (l != null) l.say(0, Json.str(r, "text", ""));
                else throw new Refusal(409, null, "Nobody is here to hear it");
                return Map.of("ok", true);
            }
            case "/v1/arrange" -> {
                if (m == null) throw new Refusal(409, null, "No game is running");
                Lobby.arrange(m, m.host(), r);
                return Map.of("ok", true);
            }
            case "/v1/lobby/open" -> {
                synchronized (Main.class) {
                    closeLobby();
                    lobby = new Lobby(r, friendsPort, decks, images);
                    return lobby.opened();
                }
            }
            case "/v1/lobby/close" -> {
                // Not behind a game that is just being dealt: closing ends that one too.
                if (l != null) closeLobby();
                return Map.of("ok", true);
            }
            default -> { }
        }
        if (l == null) throw new Refusal(409, null, "No lobby is open");
        switch (path) {
            case "/v1/lobby/start" -> {
                synchronized (Main.class) {
                    if (lobby != l) throw new Refusal(409, null, "No lobby is open");
                    Match begun = l.start();
                    if (begun.stopped) throw new Refusal(409, "closed", "The lobby was closed");
                    if (match != null) match.stop();
                    match = begun;
                    return Map.of("ok", true, "game", begun.id);
                }
            }
            case "/v1/lobby/me" -> {
                return l.me(0, r);
            }
            case "/v1/lobby/seat" -> l.setSeat(r);
            default -> l.kick(r);
        }
        return Map.of("ok", true);
    }

    private static void closeLobby() {
        Lobby l = lobby;
        if (l == null) return;
        lobby = null;
        if (!l.close()) match = null;
    }

    private static synchronized void startGame(HttpExchange x) throws IOException {
        JsonObject request = body(x);
        if (request.has("saved") && request.get("saved").getAsBoolean()) {
            if (Save.summary() == null) throw new IllegalStateException("There is no saved game");
            JsonObject saved = Save.load();
            if (!Save.friends(saved).isEmpty()) throw new IllegalStateException("This game was played with friends. Open a lobby to go on with it.");
            closeLobby();
            if (match != null) match.stop();
            match = Match.resume(images, Json.num(request, "pace", 700), saved);
            reply(x, 200, Map.of("ok", true, "game", match.id));
            return;
        }
        closeLobby();
        if (match != null) match.stop();
        match = Match.start(request, decks, images);
        for (String key : List.of("deck", "ai", "pace", "seat")) Settings.put(key, request.get(key));
        reply(x, 200, Map.of("ok", true, "game", match.id));
    }

    private static void events(HttpExchange x) throws IOException, InterruptedException {
        var q = query(x);
        long after = Long.parseLong(q.getOrDefault("after", "0"));
        double hold = Math.min(30, Double.parseDouble(q.getOrDefault("hold", "20")));
        String game = q.getOrDefault("game", "");
        Match m = match;
        if (m == null) reply(x, 200, Map.of("game", "", "v", 0));
        else send(x, 200, "application/json", m.host().changes(m.id.equals(game) ? after : 0, hold).getBytes(StandardCharsets.UTF_8));
    }

    private static Map<String, String> query(HttpExchange x) {
        var out = new HashMap<String, String>();
        String query = x.getRequestURI().getQuery();
        for (String part : (query == null ? "" : query).split("&")) {
            String[] kv = part.split("=", 2);
            if (kv.length == 2) out.put(kv[0], kv[1]);
        }
        return out;
    }

    private static JsonObject body(HttpExchange x) throws IOException {
        byte[] raw = x.getRequestBody().readNBytes(1 << 20);
        return raw.length == 0 ? new JsonObject()
                : JsonParser.parseString(new String(raw, StandardCharsets.UTF_8)).getAsJsonObject();
    }

    private static void reply(HttpExchange x, int code, Object body) throws IOException {
        send(x, code, "application/json", Json.GSON.toJson(body).getBytes(StandardCharsets.UTF_8));
    }

    private static void send(HttpExchange x, int code, String type, byte[] body) throws IOException {
        x.getResponseHeaders().set("Content-Type", type);
        if (x.getRequestMethod().equals("HEAD")) {
            x.getResponseHeaders().set("Content-Length", String.valueOf(body.length));
            x.sendResponseHeaders(code, -1);
            return;
        }
        x.sendResponseHeaders(code, body.length);
        x.getResponseBody().write(body);
    }
}
