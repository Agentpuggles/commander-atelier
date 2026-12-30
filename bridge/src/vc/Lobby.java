package vc;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.TimeUnit;
import java.util.regex.Pattern;

/**
 * Where a game with friends is put together, and what they may do through their own door before, during and after it.
 * See docs/MULTIPLAYER.md. Whatever comes from a friend is checked here and rebuilt before anything else gets it.
 */
final class Lobby implements Door.Rooms {
    /** Of these calls. A client made for another number does not fit. */
    static final int VERSION = 2;
    static final String RELEASE = System.getenv().getOrDefault("ATELIER_VERSION", "unknown");

    static boolean compatible(String protocol, String release) {
        return String.valueOf(VERSION).equals(protocol) && !"unknown".equals(RELEASE) && RELEASE.equals(release);
    }
    private static final String LETTERS = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
    private static final Pattern PICTURE = Pattern.compile("/img/([0-9a-f]{1,40})\\.(png|jpg)");
    private static final Pattern NUMBER = Pattern.compile("-?\\d{1,9}");
    /** Goes on counting from one lobby to the next, so that waiting for news works across them. */
    private static long version;

    /** One of the four at the table. */
    private static final class Place {
        final int at;
        boolean human;
        String name = "";
        String level = "";
        /** The deck, or null for a random one. */
        Decks.Entry deck;
        /** Whether a deck was chosen, a random one included. */
        boolean chosen;
        boolean ready;
        /** What a friend proves with that this seat is theirs. Null while nobody sits here. */
        String token;
        boolean connected;
        long seen;
        int busy;
        int waiting;
        // Everything a friend asks for has its own allowance, so nobody can use up what the others need.
        final Allowance calls = new Allowance(120, 40), pictures = new Allowance(600, 100), decks = new Allowance(6, 0.5),
                words = new Allowance(5, 1), places = new Allowance(30, 10);

        Place(int at) {
            this.at = at;
        }
    }

    private final Decks decks;
    private final Images images;
    private final Door door;
    private final String code;
    private final boolean lan;
    private final int pace;
    private final Place[] places = new Place[4];
    private final List<Map<String, Object>> said = new ArrayList<>();
    private final ScheduledFuture<?> ticking;
    /** For strangers all together. A right code costs nothing, a wrong one does. */
    private final Allowance wrong = new Allowance(20, 5), strangers = new Allowance(200, 100);
    /** The game to go on with, until it has begun. */
    private JsonObject saved;
    private Match match;
    private boolean starting;
    private boolean open = true;

    /** Opens the lobby and the friends' door. */
    Lobby(JsonObject request, int port, Decks decks, Images images) throws IOException {
        this.decks = decks;
        this.images = images;
        pace = Json.num(request, "pace", 700);
        lan = request.has("lan") && request.get("lan").getAsBoolean();
        for (int i = 0; i < 4; i++) places[i] = new Place(i);
        Place host = places[0];
        if (request.has("saved") && request.get("saved").getAsBoolean()) {
            if (Save.summary() == null) throw new IllegalStateException("There is no saved game");
            saved = Save.load();
            var players = Match.players(saved);
            for (Place p : places) {
                var who = players.get(p.at);
                p.human = who.human();
                p.name = who.name();
                p.level = who.level();
                p.deck = who.deck();
                p.chosen = true;
                p.ready = !p.human;
            }
        } else {
            String name = Match.clean(Json.str(request, "name", ""));
            host.name = name.isEmpty() ? "Host" : name;
            choose(host, decks.pick(Json.str(request, "deck", "random")), Json.str(request, "deck", "random"));
            JsonArray others = request.has("seats") ? request.getAsJsonArray("seats") : new JsonArray();
            for (int i = 1; i < 4; i++) set(places[i], i <= others.size() ? others.get(i - 1).getAsJsonObject() : new JsonObject());
        }
        host.human = true;
        host.ready = true;
        host.connected = true;
        var letters = new StringBuilder();
        for (int i = 0; i < 6; i++) letters.append(LETTERS.charAt(new java.security.SecureRandom().nextInt(LETTERS.length())));
        code = letters.toString();
        door = new Door(port, lan, this);
        ticking = Match.CLOCK.scheduleWithFixedDelay(this::tick, 1, 1, TimeUnit.SECONDS);
        synchronized (this) {
            changed();
        }
    }

    // ---- What the host does ----

    /** A human's or an AI's place, as the host wants it. */
    private void set(Place p, JsonObject wanted) {
        String kind = Json.str(wanted, "kind", "ai");
        if (!kind.equals("ai") && !kind.equals("human")) throw new IllegalArgumentException("A seat is for \"human\" or \"ai\"");
        boolean human = kind.equals("human");
        String level = human ? "" : Match.level(wanted);
        String wish = Json.str(wanted, "deck", "random");
        var deck = human ? null : decks.pick(wish);
        String name = Match.clean(Json.str(wanted, "name", ""));
        p.human = human;
        p.level = level;
        p.chosen = false;
        p.deck = null;
        if (!human) choose(p, deck, wish);
        p.ready = p.connected = !human;
        p.name = "";
        if (!human) p.name = Match.free(name.isEmpty() ? List.of("", "Rowan", "Sage", "Iris").get(p.at) : name, names(p));
    }

    private static void choose(Place p, Decks.Entry deck, String wish) {
        p.deck = wish.isEmpty() || wish.equals("random") ? null : deck; // a random one is drawn at the start
        p.chosen = true;
    }

    private List<String> names(Place but) {
        var out = new ArrayList<String>();
        for (Place p : places) if (p != but && p != null && !p.name.isEmpty()) out.add(p.name);
        return out;
    }

    Map<String, Object> opened() {
        return Map.of("ok", true, "code", code, "port", door.port(), "lan", lan);
    }

    synchronized void setSeat(JsonObject request) {
        Place p = other(request);
        if (playing()) throw new Refusal(400, "started", "The game has already started");
        if (saved != null) throw new IllegalStateException("The seats of a saved game stay as they are");
        if (p.token != null) throw new IllegalStateException(p.name + " sits there");
        set(p, request);
        changed();
    }

    private Place other(JsonObject request) {
        int at = Json.num(request, "seat", -1);
        if (at < 1 || at > 3) throw new IllegalArgumentException("Which seat? 1 to 3");
        return places[at];
    }

    synchronized void kick(JsonObject request) {
        Place p = other(request);
        if (p.token == null) throw new IllegalStateException("Nobody sits there");
        empty(p, " was sent away.");
    }

    /** Nobody sits here any more. In a game this player gives up. */
    private void empty(Place p, String how) {
        String name = p.name;
        p.token = null;
        p.ready = p.connected = false;
        if (saved == null) {
            p.chosen = false;
            p.deck = null;
            p.name = "";
        }
        if (playing() && match != null && match.human(p.at)) {
            match.tell(name + how);
            match.connected(p.at, false);
            match.giveUp(match.seat(p.at));
        }
        changed();
    }

    /** Begins the game once everybody is ready. Takes a while, and nobody has to wait for it to look at the lobby. */
    Match start() {
        List<Match.Who> players = new ArrayList<>();
        JsonObject goOn;
        synchronized (this) {
            if (!open) throw new IllegalStateException("The lobby is closed");
            if (playing()) throw new Refusal(400, "started", "The game has already started");
            for (Place p : places) {
                if (!p.human) continue;
                if (p.at > 0 && p.token == null) throw new IllegalStateException(p.name.isEmpty() ? "Seat " + p.at + " is still empty" : p.name + " is not here yet");
                if (!p.connected) throw new IllegalStateException(p.name + " is not connected");
                if (!p.ready) throw new IllegalStateException(p.name + " is not ready");
            }
            for (Place p : places) {
                var deck = p.deck != null ? p.deck : p.human && p.at > 0 ? decks.pickReadyMade("random") : decks.pick("random");
                players.add(new Match.Who(p.name, p.human, p.level, deck));
            }
            goOn = saved;
            starting = true;
            changed();
        }
        Match begun = null;
        try {
            begun = goOn != null ? Match.resume(images, pace, goOn) : Match.start(players, pace, true, images);
            return begun;
        } finally {
            synchronized (this) {
                starting = false;
                if (begun != null) {
                    match = begun;
                    saved = null;
                    for (Place p : places) {
                        if (p.at == 0 || !p.human) continue;
                        p.ready = false; // for the next game
                        match.connected(p.at, p.connected);
                        // They may have left while Forge was dealing.
                        if (p.token == null) match.giveUp(match.seat(p.at));
                    }
                    if (!open) begun.stop();
                }
                changed();
            }
        }
    }

    /**
     * Closes the door. If friends are still playing, the game ends with it: without them it would wait for ever. It stays
     * saved. Returns whether the host's game goes on.
     */
    boolean close() {
        boolean goesOn = true;
        synchronized (this) {
            if (!open) return true;
            open = false;
            if (match != null && !match.over()) {
                for (Place p : places) {
                    Seat s = p.at == 0 ? null : match.seat(p.at);
                    if (s != null && !s.out && s.me != null && !s.me.getHasLost()) goesOn = false;
                }
                if (!goesOn) {
                    match.tell("The host closed the table.");
                    match.stop();
                }
            }
            changed();
        }
        ticking.cancel(false);
        // Those who wait for news get told before the door shuts.
        Match.CLOCK.schedule(door::close, 1500, TimeUnit.MILLISECONDS);
        return goesOn;
    }

    // ---- Seen by all ----

    private boolean playing() {
        return starting || match != null && !match.over();
    }

    private void changed() {
        synchronized (Lobby.class) {
            version++;
        }
        notifyAll();
    }

    private static long version() {
        synchronized (Lobby.class) {
            return version;
        }
    }

    private void tick() {
        try {
            door.sweep();
            synchronized (this) {
                boolean news = false;
                for (Place p : places) {
                    if (p.at == 0 || p.token == null) continue;
                    boolean now = p.busy > 0 || System.nanoTime() - p.seen < 6_000_000_000L;
                    if (now == p.connected) continue;
                    p.connected = now;
                    news = true;
                    if (match == null || !match.human(p.at)) continue;
                    match.connected(p.at, now);
                    if (playing()) match.tell(p.name + (now ? " is back." : " lost the connection."));
                }
                if (news) changed();
            }
        } catch (RuntimeException e) {
            e.printStackTrace();
        }
    }

    /** What the host sees, or a friend who holds this token. */
    Map<String, Object> look(long after, double hold, String token) throws InterruptedException {
        long end = System.nanoTime() + (long) (hold * 1e9);
        synchronized (this) {
            while (version() <= after && open && (token == null || find(token) != null)) {
                long left = (end - System.nanoTime()) / 1_000_000;
                if (left <= 0) break;
                wait(left);
            }
            Place me = token == null ? places[0] : find(token);
            if (me == null) throw gone();
            var out = new LinkedHashMap<String, Object>();
            out.put("open", open);
            out.put("v", version());
            if (me.at == 0) {
                out.put("code", code);
                out.put("port", door.port());
                out.put("lan", lan);
            }
            out.put("you", me.at);
            out.put("game", match == null || match.stopped ? "" : match.id);
            out.put("saved", saved != null);
            out.put("starting", starting);
            var seats = new ArrayList<Map<String, Object>>();
            for (Place p : places) {
                var one = new LinkedHashMap<String, Object>();
                one.put("place", p.at);
                one.put("kind", p.human ? "human" : "ai");
                one.put("name", p.name);
                one.put("level", p.level);
                one.put("commander", p.deck == null ? "" : p.deck.commander());
                one.put("random", p.chosen && p.deck == null);
                one.put("ready", p.ready);
                one.put("connected", p.connected);
                seats.add(one);
            }
            out.put("seats", seats);
            out.put("said", List.copyOf(said));
            return out;
        }
    }

    /** Name, deck and ready, for the host (0) or a friend. */
    Map<String, Object> me(int at, JsonObject r) {
        Place p = places[at];
        Decks.Entry deck = null;
        List<String> notes = List.of();
        String token;
        synchronized (this) {
            if (playing()) throw new Refusal(400, "started", "The game has already started");
            if (saved != null && (r.has("deck") || r.has("list") || r.has("name"))) throw new Refusal(400, null, "Names and decks of a saved game stay as they are");
            token = p.token;
        }
        String wish = null;
        if (r.has("list")) {
            var read = Decks.sent(Json.str(r, "list", ""), Json.str(r, "listName", ""), Json.str(r, "commander", ""));
            if (read.problem() != null) return Map.of("ok", false, "error", read.problem(), "notes", read.notes());
            deck = Decks.entry(read.name(), read.deck());
            notes = read.notes();
            wish = "list";
        } else if (r.has("deck")) {
            wish = Json.str(r, "deck", "random");
            try {
                deck = at == 0 ? decks.pick(wish) : decks.pickReadyMade(wish);
            } catch (IllegalArgumentException e) {
                throw new Refusal(400, null, "There is no such deck");
            }
        }
        synchronized (this) {
            if (at > 0 && (token == null || !token.equals(p.token))) throw gone();
            if (playing()) throw new Refusal(400, "started", "The game has already started");
            if (r.has("name")) {
                String name = Match.clean(Json.str(r, "name", ""));
                if (!name.isEmpty()) p.name = Match.free(name, names(p));
            }
            if (deck != null) {
                choose(p, deck, wish);
                if (at > 0) p.ready = false; // unless it is said again
            }
            if (r.has("ready")) {
                boolean ready = r.get("ready").getAsBoolean();
                if (ready && !p.chosen) throw new Refusal(400, null, "Choose a deck first");
                p.ready = ready || at == 0;
            }
            changed();
            return Map.of("ok", true, "name", p.name, "commander", p.deck == null ? "" : p.deck.commander(), "ready", p.ready, "notes", notes);
        }
    }

    /** Words for everybody, as a line in the game's log and in the lobby. */
    synchronized void say(int at, String text) {
        String clean = text.replaceAll("\\p{C}", " ").replaceAll("\\s+", " ").strip();
        if (clean.codePointCount(0, clean.length()) > 200) clean = clean.substring(0, clean.offsetByCodePoints(0, 200));
        if (clean.isEmpty()) throw new Refusal(400, null, "Nothing to say");
        said.add(Map.of("place", at, "name", places[at].name, "text", clean));
        if (said.size() > 30) said.remove(0);
        if (match != null && !match.stopped) match.said(at, places[at].name, clean);
        changed();
    }

    // ---- The friends' door ----

    private static Refusal gone() {
        return new Refusal(401, null, "This seat is not yours any more");
    }

    /** Looks at every seat, however early one fits, so the time it takes says nothing. */
    private Place find(String token) {
        Place found = null;
        byte[] shown = token.getBytes(StandardCharsets.UTF_8);
        for (Place p : places) if (p.token != null && MessageDigest.isEqual(p.token.getBytes(StandardCharsets.UTF_8), shown)) found = p;
        return found;
    }

    @Override
    public synchronized Object guest(String token) {
        return find(token);
    }

    @Override
    public int limit(String path, boolean guest) {
        if (!guest) return path.equals("/v1/join") ? 1024 : 0;
        return path.equals("/v1/lobby/me") ? 64 << 10 : path.equals("/v1/arrange") ? 8 << 10 : 4 << 10;
    }

    @Override
    public Door.Answer answer(Door.Request r, Object guest) {
        Place p = (Place) guest;
        if (p != null) synchronized (this) {
            p.busy++;
            if (!p.connected) Match.CLOCK.execute(this::tick);
        }
        try {
            return p == null ? stranger(r) : friend(r, p);
        } catch (Refusal e) {
            var body = new LinkedHashMap<String, Object>(Map.of("ok", false, "error", e.getMessage()));
            if (e.why != null) body.put("why", e.why);
            return Door.json(e.code, body);
        } catch (InterruptedException e) {
            return Door.json(503, Map.of("ok", false, "error", "Closing", "why", "closed"));
        } catch (RuntimeException | StackOverflowError e) {
            // The cause can name files and classes, so it stays here.
            System.err.println("A friend's request to " + r.path().replaceAll("[^\\w/.]", "?") + " failed: " + e.getClass().getName());
            return Door.json(400, Map.of("ok", false, "error", "That request makes no sense"));
        } finally {
            if (p != null) synchronized (this) {
                p.busy--;
                p.seen = System.nanoTime();
            }
        }
    }

    private Door.Answer stranger(Door.Request r) {
        if (!strangers.take()) {
            r.visit().wrong = 5; // ends the connection
            throw new Refusal(429, "busy", "Too many are asking at once. Try again.");
        }
        return switch (r.method() + " " + r.path()) {
            case "GET /v1/hello" -> hello();
            case "POST /v1/join" -> Door.json(200, join(object(r.body()), r.visit()));
            default -> throw gone();
        };
    }

    private static Door.Answer hello() {
        return Door.json(200, Map.of("ok", true, "app", "virtual-commander", "version", VERSION, "release", RELEASE));
    }

    private synchronized Map<String, Object> join(JsonObject r, Door.Visit visit) {
        Place known = find(text(r, "token", 64));
        if (known != null) return Map.of("ok", true, "token", known.token, "place", known.at);
        if (!open) throw new Refusal(403, "closed", "This lobby is closed");
        // Without this a program could try all codes. Whoever has a seat already never comes this far.
        if (wrong.empty()) throw new Refusal(429, "busy", "Too many wrong codes just now. Try again in a moment.");
        byte[] shown = text(r, "code", 16).strip().toUpperCase(java.util.Locale.ROOT).getBytes(StandardCharsets.UTF_8);
        if (!MessageDigest.isEqual(code.getBytes(StandardCharsets.UTF_8), shown)) {
            wrong.take();
            visit.wrong++;
            throw new Refusal(403, "code", "That code is not right");
        }
        String theirs = text(r, "version", 16);
        if (!compatible(theirs, text(r, "release", 32)))
            throw new Refusal(403, "version", "You and the host have different versions of the game");
        if (playing()) throw new Refusal(403, "started", "The game has already started");
        String name = Match.clean(text(r, "name", 100));
        Place free = null;
        for (Place p : places)
            if (free == null && p.at > 0 && p.human && p.token == null && (saved == null || p.name.equalsIgnoreCase(name))) free = p;
        if (free == null && saved != null) {
            var names = new ArrayList<String>();
            for (Place p : places) if (p.at > 0 && p.human && p.token == null) names.add(p.name);
            if (!names.isEmpty()) throw new Refusal(403, "name", "This is a saved game. Join with the name you had: " + String.join(", ", names));
        }
        if (free == null) throw new Refusal(403, "full", "Every seat is taken");
        if (saved == null) free.name = Match.free(name.isEmpty() ? "Friend" : name, names(free));
        else free.ready = true;
        free.token = Match.token(32);
        free.connected = true;
        free.seen = System.nanoTime();
        changed();
        return Map.of("ok", true, "token", free.token, "place", free.at);
    }

    private Door.Answer friend(Door.Request r, Place p) throws InterruptedException {
        var picture = PICTURE.matcher(r.path());
        if (picture.matches()) return picture(p, picture.group(1));
        if (!p.calls.take()) throw busy();
        switch (r.method() + " " + r.path()) {
            case "GET /v1/hello" -> {
                return hello();
            }
            case "POST /v1/join" -> {
                return Door.json(200, Map.of("ok", true, "token", r.token(), "place", p.at));
            }
            case "POST /v1/leave" -> {
                synchronized (this) {
                    if (find(r.token()) == p) empty(p, " left.");
                }
                return Door.json(200, Map.of("ok", true));
            }
            case "GET /v1/lobby" -> {
                return waiting(p, () -> Door.json(200, look(after(r), hold(r), r.token())));
            }
            case "POST /v1/lobby/me" -> {
                JsonObject wanted = object(r.body());
                if (!p.decks.take() && (wanted.has("list") || wanted.has("deck"))) throw busy();
                return Door.json(200, me(p.at, wish(wanted)));
            }
            case "GET /v1/decks" -> {
                if (!p.decks.take()) throw busy();
                return Door.json(200, Map.of("decks", decks.readyMade()));
            }
            case "GET /v1/events" -> {
                Match m = match(p);
                return waiting(p, () -> {
                    String news = m.seat(p.at).changes(m.id.equals(r.query().get("game")) ? after(r) : 0, hold(r));
                    if (guest(r.token()) != p) throw gone();
                    return new Door.Answer(200, "application/json", news.getBytes(StandardCharsets.UTF_8));
                });
            }
            case "POST /v1/intent" -> {
                return Door.json(200, match(p).seat(p.at).intent(intent(object(r.body()))));
            }
            case "POST /v1/say" -> {
                if (!p.words.take()) throw busy();
                say(p.at, text(object(r.body()), "text", 1000));
                return Door.json(200, Map.of("ok", true));
            }
            case "POST /v1/arrange" -> {
                if (!p.places.take()) throw busy();
                Match m = match(p);
                arrange(m, m.seat(p.at), object(r.body()));
                return Door.json(200, Map.of("ok", true));
            }
            default -> throw new Refusal(404, null, "Not found");
        }
    }

    private static Refusal busy() {
        return new Refusal(429, "busy", "Too much at once. Try again in a moment.");
    }

    private synchronized Match match(Place p) {
        if (match == null || match.stopped || !match.human(p.at)) throw new Refusal(409, null, "No game is running");
        return match;
    }

    private interface Slow {
        Door.Answer get() throws InterruptedException;
    }

    /** Waiting for news holds a connection, so nobody may do it too often at a time. */
    private Door.Answer waiting(Place p, Slow what) throws InterruptedException {
        synchronized (this) {
            if (p.waiting >= 6) throw busy();
            p.waiting++;
        }
        try {
            return what.get();
        } finally {
            synchronized (this) {
                p.waiting--;
            }
        }
    }

    /** Only what this player has been shown: the others are cards in somebody's deck, and to know that is worth something. */
    private Door.Answer picture(Place p, String id) {
        if (!p.pictures.take()) throw busy();
        if (!match(p).seat(p.at).pictures.contains(id)) throw new Refusal(404, null, "No such picture");
        byte[] photo = images.picture(id);
        try {
            byte[] picture = photo != null ? photo : images.draw(id);
            if (picture == null) throw new Refusal(404, null, "No such picture");
            return new Door.Answer(200, photo != null ? "image/jpeg" : "image/png", picture);
        } catch (IOException e) {
            throw new Refusal(404, null, "No such picture");
        }
    }

    // ---- Reading what friends send ----

    private static JsonObject object(byte[] body) {
        if (body.length == 0) return new JsonObject();
        var read = JsonParser.parseString(new String(body, StandardCharsets.UTF_8));
        if (!read.isJsonObject()) throw new Refusal(400, null, "That request makes no sense");
        return read.getAsJsonObject();
    }

    private static String text(JsonObject o, String key, int most) {
        var value = o.get(key);
        if (value == null || !value.isJsonPrimitive()) return "";
        String text = value.getAsString();
        return text.length() > most ? text.substring(0, most) : text;
    }

    private static long after(Door.Request r) {
        String after = r.query().getOrDefault("after", "0");
        return after.matches("\\d{1,15}") ? Long.parseLong(after) : 0;
    }

    /** Never long: only at the end of it does one notice that a friend is gone. */
    private static double hold(Door.Request r) {
        String hold = r.query().getOrDefault("hold", "10");
        return hold.matches("\\d{1,4}(\\.\\d{1,6})?") ? Math.min(10, Double.parseDouble(hold)) : 10;
    }

    /** Nothing but the known fields, each with a value of the right kind. */
    private static JsonObject intent(JsonObject from) {
        var out = new JsonObject();
        for (String key : List.of("prompt", "seat", "item")) {
            String value = text(from, key, 24).replaceFirst("\\.0$", "");
            if (NUMBER.matcher(value).matches()) out.addProperty(key, Integer.parseInt(value));
        }
        for (String key : List.of("id", "kind", "card")) if (from.has(key)) out.addProperty(key, text(from, key, 64));
        if (from.has("picks")) out.addProperty("picks", text(from, "picks", 3000));
        if (from.has("text")) out.addProperty("text", text(from, "text", 200).replaceAll("\\p{C}", ""));
        return out;
    }

    private static JsonObject wish(JsonObject from) {
        var out = new JsonObject();
        if (from.has("name")) out.addProperty("name", text(from, "name", 100));
        if (from.has("deck")) out.addProperty("deck", text(from, "deck", 200));
        if (from.has("list")) out.addProperty("list", text(from, "list", 64 << 10));
        if (from.has("listName")) out.addProperty("listName", text(from, "listName", 200));
        if (from.has("commander")) out.addProperty("commander", text(from, "commander", 200));
        if (from.has("ready")) out.addProperty("ready", text(from, "ready", 5).equals("true"));
        return out;
    }

    /** Where cards are laid, from the host or a friend. All or nothing. */
    static void arrange(Match match, Seat seat, JsonObject r) {
        var places = new LinkedHashMap<String, double[]>();
        if (r.has("cards")) {
            if (!r.get("cards").isJsonArray() || r.getAsJsonArray("cards").size() > 60) throw new Refusal(400, null, "At most 60 cards at once");
            for (var e : r.getAsJsonArray("cards")) {
                if (!e.isJsonObject()) throw new Refusal(400, null, "That request makes no sense");
                JsonObject one = e.getAsJsonObject();
                places.put(text(one, "card", 64), text(one, "tidy", 5).equals("true") ? null : new double[] {number(one, "x", 40), number(one, "z", 40), number(one, "turn", 180)});
            }
        }
        match.arrange(seat, text(r, "clear", 5).equals("true"), places);
    }

    private static double number(JsonObject o, String key, double most) {
        String value = text(o, key, 40);
        if (value.isEmpty()) value = "0";
        double n = value.matches("-?\\d{1,9}(\\.\\d{1,25})?([eE]-?\\d{1,2})?") ? Double.parseDouble(value) : Double.NaN;
        if (!(Math.abs(n) <= most)) throw new Refusal(400, null, "\"" + key + "\" goes from -" + (int) most + " to " + (int) most);
        return Math.round(n * 1000) / 1000.0;
    }
}
