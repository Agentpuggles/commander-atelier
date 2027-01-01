package vc;

import com.google.common.eventbus.Subscribe;
import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import forge.LobbyPlayer;
import forge.ai.PlayerControllerAi;
import forge.deck.Deck;
import forge.deck.io.DeckSerializer;
import forge.game.*;
import forge.game.card.CardView;
import forge.game.event.GameEventCardChangeZone;
import forge.game.event.GameEventPlayerPriority;
import forge.game.phase.PhaseType;
import forge.game.player.Player;
import forge.game.player.PlayerView;
import forge.game.player.RegisteredPlayer;
import forge.game.spellability.StackItemView;
import forge.game.zone.ZoneType;
import forge.gamemodes.match.HostedMatch;
import forge.gui.FThreads;
import forge.gui.interfaces.IGuiGame;
import forge.item.PaperCard;
import forge.localinstance.properties.ForgePreferences.FPref;
import forge.model.FModel;
import forge.player.GamePlayerUtil;
import forge.player.LobbyPlayerHuman;
import forge.player.PlayerControllerHuman;
import forge.util.FileSection;

import java.io.IOException;
import java.security.SecureRandom;
import java.util.*;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.TimeUnit;

/**
 * One running game with one to four humans, each with a {@link Seat}: starting, pace, pause, saving, and watching that
 * Forge still plays. Forge decides everything; nothing here works out a rule.
 */
final class Match {
    private static final SecureRandom RANDOM = new SecureRandom();
    static final ScheduledExecutorService CLOCK = Executors.newSingleThreadScheduledExecutor(r -> {
        var t = new Thread(r, "vc-clock");
        t.setDaemon(true);
        return t;
    });
    static final List<String> LEVELS = List.of("Cautious", "Default", "Reckless", "Hard", "Hardest");
    private static final Set<PhaseType> MY_STOPS = EnumSet.of(PhaseType.MAIN1, PhaseType.COMBAT_DECLARE_BLOCKERS, PhaseType.MAIN2);
    private static final Set<PhaseType> THEIR_STOPS = EnumSet.of(PhaseType.COMBAT_DECLARE_ATTACKERS,
            PhaseType.END_OF_TURN);

    /** Who sits at one place, in the order of the table. The host, always a human, is the first. */
    record Who(String name, boolean human, String level, Decks.Entry deck) {}

    /** Where a player laid a card. Forgotten when somebody else controls it. */
    private record Spot(PlayerView by, CardView card, double[] at) {}

    final String id = token(6);
    final Images images;
    private int picturesFound;
    /** Everybody at the table, by place. */
    private final List<LobbyPlayer> sitting = new ArrayList<>();
    /**
     * Forge puts all humans before all AIs when a match starts, and its turns go round in that order. So it is told who
     * is human only after that, and everybody keeps their place: turns go from each place to the next.
     */
    private final HostedMatch match = new HostedMatch() {
        @Override
        public void startGame() {
            var players = getMatch().getPlayers();
            for (RegisteredPlayer p : players) p.setPlayer(sitting.get(p.getId()));
            super.startGame();
        }
    };
    /** The human at each place, or null for an AI. */
    private final Seat[] seats = new Seat[4];
    private final List<Seat> humans = new ArrayList<>();
    final boolean[] connected = {true, true, true, true};
    private volatile int pace;
    volatile boolean paused;
    final boolean autoPay;
    volatile boolean stopped;
    private ScheduledFuture<?> ticking;
    /**
     * Every thread that has played a part of this game. Paying with a Treasure or a land runs on a thread of its own while
     * the game waits for you on another, so the last one seen says nothing about the game.
     * One that ended stays listed: when all of them have, the game has stopped.
     */
    private final Set<Thread> gameThreads = ConcurrentHashMap.newKeySet();
    private volatile boolean breakNext;
    private int ticks;
    private int still;
    volatile boolean crashed;
    /** Players who gave up and are still in Forge's game. */
    private final Set<Seat> leaving = ConcurrentHashMap.newKeySet();

    // Guarded by "this", like everything in the seats.
    private List<Integer> asked = List.of();
    private final Map<Integer, Spot> spots = new HashMap<>();

    /** What a saved game needs to begin again: the decks, the AIs and who plays. */
    private JsonObject setup;
    /** Set while a saved game is being put back: Forge first deals a new game, which nobody should see. */
    volatile boolean restoring;

    // ---- Beginning and ending ----

    /** Who played the saved game. A human who was already out of it needs no seat any more. */
    static List<Who> players(JsonObject saved) {
        var levels = saved.getAsJsonArray("levels");
        var names = new ArrayList<String>();
        if (saved.has("names")) saved.getAsJsonArray("names").forEach(n -> names.add(n.getAsString()));
        String you = saved.get("name").getAsString();
        List<String> others = names(you, names);
        var humans = new HashSet<>(Set.of(0));
        if (saved.has("humans")) saved.getAsJsonArray("humans").forEach(h -> humans.add(h.getAsInt()));
        var out = new HashSet<String>();
        for (var p : saved.getAsJsonObject("game").getAsJsonArray("players"))
            if (p.getAsJsonObject().get("lost").getAsBoolean()) out.add(p.getAsJsonObject().get("name").getAsString());
        var players = new ArrayList<Who>();
        for (int i = 0; i < 4; i++) {
            JsonObject o = saved.getAsJsonArray("decks").get(i).getAsJsonObject();
            Deck deck = DeckSerializer.fromSections(FileSection.parseSections(o.get("cards").getAsString().lines().toList()));
            String name = i == 0 ? you : others.get(i - 1);
            boolean human = i == 0 || humans.contains(i) && !out.contains(name);
            String level = i == 0 ? "" : levels.get(i - 1).getAsString();
            players.add(new Who(name, human, !human && level.isEmpty() ? "Default" : level, Decks.entry(o.get("name").getAsString(), deck)));
        }
        return players;
    }

    /** Goes on with the saved game. */
    static Match resume(Images images, int pace, JsonObject saved) {
        var players = players(saved);
        var game = new Match(images, pace, true);
        game.fetch(players);
        game.restoring = true;
        game.match.setStartGameHook(() -> game.putBack(saved));
        game.begin(players);
        game.setup.add("id", saved.get("id")); // still the same game, so the same file
        return game;
    }

    /** On the game's own thread, when Forge has dealt and the first turn would begin. */
    private void putBack(JsonObject saved) {
        List<String> different;
        try {
            Game game = match.getGame();
            different = Save.read(game, saved.getAsJsonObject("game"));
            game.updateTurnForView();
            game.updatePlayerTurnForView();
            game.updatePhaseForView();
            if (saved.has("spots")) putBack(game, saved.getAsJsonArray("spots"));
        } catch (RuntimeException e) {
            e.printStackTrace();
            synchronized (this) {
                restoring = false;
                crashed = true;
                humans.forEach(Seat::publish);
                tell("The saved game could not be opened.");
            }
            throw e;
        }
        different.forEach(d -> System.out.println("Not the same after loading - " + d));
        synchronized (this) {
            restoring = false;
            for (Seat s : humans) {
                s.clearLog();
                s.say("Welcome back. The game goes on in turn " + saved.get("turn").getAsInt() + ".");
                if (!different.isEmpty()) s.say(Save.tell(different));
                s.publish();
            }
        }
    }

    /**
     * Writes the game down each time a human may act in their own main phase with nothing waiting to resolve, before the
     * question is shown. Returns true while it does so.
     */
    boolean save(Seat seat) {
        if (restoring || crashed || !seat.mayBeSaved()) return false;
        Object expected = seat.input();
        var controller = seat.controller();
        // Clicks are handled on this thread too, so nothing moves while it writes.
        FThreads.invokeInEdtLater(() -> {
            write(controller, expected);
            synchronized (this) {
                seat.saved(expected);
            }
        });
        return true;
    }

    private void write(PlayerControllerHuman controller, Object expected) {
        Game game = match.getGame();
        if (stopped || game == null || controller.getInputProxy().getInput() != expected || !Save.possible(game)
                || game.getPhaseHandler().getPlayerTurn() != controller.getPlayer()) return;
        try {
            long begun = System.nanoTime();
            var all = setup.deepCopy();
            all.add("game", Save.write(game));
            all.add("spots", writeSpots());
            all.addProperty("turn", game.getPhaseHandler().getTurn());
            all.addProperty("when", System.currentTimeMillis() / 1000);
            Save.store(all);
            if (System.getenv("VC_PORT") != null) System.out.println("Saved turn " + all.get("turn") + " in " + (System.nanoTime() - begun) / 1_000_000 + " ms");
        } catch (IOException | RuntimeException e) {
            System.err.println("The game could not be saved: " + e);
        }
    }

    boolean saved() {
        return Save.has(setup.get("id").getAsString());
    }

    /** A game that is over, or that no human plays any more, is not offered again. */
    void finished(GameView view) {
        if (stopped) return;
        if (view.isGameOver() || humans.stream().allMatch(s -> s.me != null && s.me.getHasLost())) Save.finished(setup.get("id").getAsString());
    }

    /** A game of one human against three AIs. */
    static Match start(JsonObject request, Decks decks, Images images) {
        String you = Json.str(request, "name", "You");
        var deck = new ArrayList<>(List.of(decks.pick(Json.str(request, "deck", "random"))));
        var levels = new ArrayList<>(List.of(""));
        var wanted = new ArrayList<String>();
        JsonArray ai = request.has("ai") ? request.getAsJsonArray("ai") : new JsonArray();
        for (int i = 0; i < 3; i++) {
            JsonObject seat = i < ai.size() ? ai.get(i).getAsJsonObject() : new JsonObject();
            deck.add(decks.pick(Json.str(seat, "deck", "random")));
            levels.add(level(seat));
            wanted.add(Json.str(seat, "name", ""));
        }
        var names = names(you, wanted);
        var players = new ArrayList<Who>();
        for (int i = 0; i < 4; i++) players.add(new Who(i == 0 ? you : names.get(i - 1), i == 0, levels.get(i), deck.get(i)));
        return start(players, Json.num(request, "pace", 700), !request.has("autoPay") || request.get("autoPay").getAsBoolean(), images);
    }

    static String level(JsonObject seat) {
        String level = Json.str(seat, "level", "Default");
        if (!LEVELS.contains(level)) throw new IllegalArgumentException("Unknown AI level: " + level);
        return level;
    }

    static Match start(List<Who> players, int pace, boolean autoPay, Images images) {
        var game = new Match(images, pace, autoPay);
        game.fetch(players);
        game.begin(players);
        return game;
    }

    private Match(Images images, int pace, boolean autoPay) {
        this.images = images;
        setPace(pace);
        this.autoPay = autoPay;
    }

    private void fetch(List<Who> players) {
        var printed = new ArrayList<PaperCard>();
        for (Who who : players) who.deck().deck().getAllCardsInASinglePool().forEach(c -> printed.add(c.getKey()));
        images.prepare(printed);
        images.fetchAhead(printed); // the host's own deck comes first in this list
    }

    private static final List<String> NAMES = List.of("Rowan", "Sage", "Iris");

    /** A name as it is shown: short and printable. */
    static String clean(String wanted) {
        String name = wanted.replaceAll("[\\p{C}\\[\\]]", "").replaceAll("\\s+", " ").strip();
        return name.codePointCount(0, name.length()) > 14 ? name.substring(0, name.offsetByCodePoints(0, 14)).strip() : name;
    }

    /** This name, with a number if it is taken: the log and the table tell players apart by name. */
    static String free(String name, Collection<String> taken) {
        String free = name;
        for (int n = 2; taken.stream().anyMatch(free::equalsIgnoreCase); n++) free = name + " " + n;
        return free;
    }

    /** What the three others are called: all different. */
    static List<String> names(String you, List<String> wanted) {
        var out = new ArrayList<>(List.of(you));
        for (int i = 0; i < 3; i++) {
            String name = clean(i < wanted.size() ? wanted.get(i) : "");
            out.add(free(name.isEmpty() ? NAMES.get(i) : name, out));
        }
        return List.copyOf(out.subList(1, 4));
    }

    private void begin(List<Who> players) {
        setup = new JsonObject();
        setup.addProperty("id", id);
        setup.addProperty("name", players.get(0).name());
        setup.add("levels", Json.GSON.toJsonTree(players.subList(1, 4).stream().map(Who::level).toList()));
        setup.add("names", Json.GSON.toJsonTree(players.subList(1, 4).stream().map(Who::name).toList()));
        var lists = new JsonArray();
        var humanPlaces = new JsonArray();
        var variants = Set.of(GameType.Commander);
        var registered = new ArrayList<RegisteredPlayer>();
        var guis = new HashMap<RegisteredPlayer, IGuiGame>();
        for (int i = 0; i < 4; i++) {
            Who who = players.get(i);
            var one = new JsonObject();
            one.addProperty("name", who.deck().name());
            one.addProperty("cards", String.join("\n", text(who.deck().deck())));
            lists.add(one);
            var seat = RegisteredPlayer.forVariants(4, variants, new Deck(who.deck().deck()), null, false, null, null);
            seat.setTeamNumber(i);
            seat.setId(i); // Forge gives this number to the player, so it tells the place everywhere
            sitting.add(who.human() ? new LobbyPlayerHuman(who.name()) : GamePlayerUtil.createAiPlayer(who.name(), i, who.level()));
            registered.add(seat.setPlayer(new LobbyPlayerHuman(who.name())));
            if (!who.human()) continue;
            humanPlaces.add(i);
            seats[i] = new Seat(this, i);
            humans.add(seats[i]);
            guis.put(seat, seats[i].gui);
        }
        setup.add("decks", lists);
        setup.add("humans", humanPlaces);
        // With several humans Forge would rest a moment for each of them at every step they have no part in.
        for (FPref rest : List.of(FPref.YIELD_SKIP_PHASE_DELAY, FPref.YIELD_SKIP_RESOLVE_DELAY)) FModel.getPreferences().setPref(rest, humans.size() > 1);
        var rules = new GameRules(GameType.Constructed);
        rules.setGamesPerMatch(1);
        match.startMatch(rules, variants, registered, guis, null);
        match.getGame().subscribeToEvents(this);
        // Without this every hosted AI searches equally hard, whatever its level.
        for (Player p : match.getGame().getPlayers())
            if (p.getController() instanceof PlayerControllerAi ai) ai.getAi().setFlatMonteCarloMaxOverride(false);
        // Where Forge stops for a human when nothing is waiting to resolve. Spells and attacks still ask.
        for (Seat s : humans) {
            var stops = s.controller().getYieldController();
            for (PlayerView p : s.gui.getGameView().getPlayers())
                for (PhaseType phase : PhaseType.values())
                    stops.setSkipPhase(p, phase, !(p.equals(s.me) ? MY_STOPS : THEIR_STOPS).contains(phase));
        }
        ticking = CLOCK.scheduleWithFixedDelay(() -> {
            try {
                tick();
            } catch (RuntimeException e) {
                e.printStackTrace();
            }
        }, 250, 250, TimeUnit.MILLISECONDS);
        for (Who who : players) tell(who.name() + " plays " + who.deck().name());
    }

    private static List<String> text(Deck deck) {
        var out = new ArrayList<>(List.of("[metadata]", "Name=" + deck.getName()));
        for (var section : deck) {
            out.add("[" + section.getKey() + "]");
            out.addAll(List.of(section.getValue().toCardList("\n").split("\n")));
        }
        return out;
    }

    void stop() {
        stopped = true;
        synchronized (this) {
            humans.forEach(Seat::letGo);
            notifyAll();
        }
        try {
            if (ticking != null) ticking.cancel(false);
            var controllers = new ArrayList<PlayerControllerHuman>();
            for (Seat s : humans) if (s.controller() != null) controllers.add(s.controller());
            var game = match.getGame();
            // Let go of the question Forge is waiting on, so the old game's thread can finish.
            if (game != null && !game.isGameOver()) game.setGameOver(GameEndReason.Draw);
            for (int i = 0; i < 5; i++) {
                try {
                    for (var c : controllers) c.getInputQueue().onGameOver(true);
                    match.endCurrentGame();
                    break;
                } catch (ConcurrentModificationException e) {
                    // The released thread changed the list while it was being read; go again.
                }
            }
        } catch (RuntimeException e) {
            System.err.println("Ending the old game: " + e);
        }
    }

    // ---- The seats ----

    /** The human at this place, or null. */
    Seat seat(int place) {
        return seats[place];
    }

    Seat host() {
        return seats[0];
    }

    boolean human(int place) {
        return seats[place] != null;
    }

    /** Whether nobody will play this game any more. */
    boolean over() {
        GameView view = host().gui.getGameView();
        return stopped || crashed || view != null && view.isGameOver();
    }

    void tell(String line) {
        humans.forEach(s -> s.say(line));
    }

    synchronized void said(int place, String name, String text) {
        humans.forEach(s -> s.said(place, name, text));
    }

    /** Called with the lock held. */
    void publishOthers(Seat but) {
        for (Seat s : humans) if (s != but) s.publish();
    }

    /** Seats that Forge waits for, as this one counts them: itself is 0. */
    List<Integer> waiting(int place) {
        var out = new ArrayList<Integer>();
        for (Seat s : humans) if (s.asked) out.add((s.place - place + 4) % 4);
        Collections.sort(out);
        return out;
    }

    /** Called with the lock held after a question may have come or gone. */
    void askedChanged() {
        // Telling everybody can show that another question has gone meanwhile.
        for (var now = waiting(0); !now.equals(asked); now = waiting(0)) {
            asked = now;
            humans.forEach(Seat::refresh);
        }
    }

    synchronized void connected(int place, boolean now) {
        if (connected[place] == now) return;
        connected[place] = now;
        humans.forEach(Seat::refresh);
    }

    /**
     * A player gives up. Forge takes them out only between two steps of the game: in the middle of one, its own thread
     * would trip over the cards that go. Until then their questions are answered for them.
     */
    void giveUp(Seat seat) {
        synchronized (this) {
            if (seat.out || seat.me == null || seat.me.getHasLost() || over()) return;
            seat.out = true;
            leaving.add(seat);
            seat.letGo();
        }
        FThreads.invokeInEdtLater(() -> {
            // Forge waits for somebody who has priority. Clicks are handled on this thread too, so it keeps waiting.
            for (Seat s : humans) {
                var controller = s.controller();
                if (controller != null && !restoring && controller.getInputProxy().getInput() instanceof forge.gamemodes.match.input.InputPassPriority) {
                    takeOut();
                    return;
                }
            }
        });
    }

    /** Forge tells this on its own thread each time a player gets priority. */
    @Subscribe
    public void on(GameEventPlayerPriority event) {
        forgetDeparted(match.getGame());
        if (!restoring) takeOut();
    }

    /**
     * Drops commander damage dealt by the commanders of players who are out. Forge cannot copy a game that still
     * holds it, and the AI then stops looking ahead for the rest of the game. What the table shows stays.
     */
    static void forgetDeparted(forge.game.Game game) {
        var in = game.getPlayers();
        for (Player p : in)
            for (var it = p.getCommanderDamage().iterator(); it.hasNext(); )
                if (!in.contains(it.next().getKey().getOwner())) it.remove();
    }

    private void takeOut() {
        for (Seat s : leaving)
            if (leaving.remove(s) && !stopped && !s.controller().getPlayer().hasLost()) s.controller().concede();
    }

    // ---- Where players lay their cards ----

    /** Looks only. Never asks or tells Forge anything. A card without a place goes back to where the table puts it. */
    synchronized void arrange(Seat seat, boolean clear, Map<String, double[]> places) {
        if (clear)
            for (var it = spots.values().iterator(); it.hasNext(); ) {
                Spot spot = it.next();
                if (!spot.by.equals(seat.me)) continue;
                it.remove();
                humans.forEach(s -> s.arranged(spot.card, null));
            }
        places.forEach((handle, at) -> {
            CardView card = seat.own(handle);
            if (card == null) return; // it left while the player was moving it
            if (at == null) spots.remove(card.getId());
            else spots.put(card.getId(), new Spot(seat.me, card, at));
            humans.forEach(s -> s.arranged(card, at));
        });
    }

    /** Where this card on the battlefield was laid, or null. */
    double[] spot(CardView card) {
        Spot spot = spots.get(card.getId());
        if (spot == null) return null;
        if (spot.by.equals(card.getController())) return spot.at;
        spots.remove(card.getId());
        return null;
    }

    @Subscribe
    public synchronized void on(GameEventCardChangeZone event) {
        if (event.card() != null && event.from() != null && event.from().zoneType() == ZoneType.Battlefield) spots.remove(event.card().getId());
    }

    /** Cards get new numbers when a game is put back, so they are written down by name. */
    private synchronized JsonArray writeSpots() {
        var out = new JsonArray();
        for (Spot spot : spots.values()) {
            if (spot.card.getZone() != ZoneType.Battlefield || spot.card.isFaceDown() || !spot.by.equals(spot.card.getController())) continue;
            var one = new JsonObject();
            one.addProperty("place", spot.by.getId());
            one.addProperty("card", spot.card.getCurrentState().getName());
            one.add("at", Json.GSON.toJsonTree(spot.at));
            out.add(one);
        }
        return out;
    }

    private synchronized void putBack(Game game, JsonArray saved) {
        for (var e : saved) {
            JsonObject one = e.getAsJsonObject();
            int place = one.get("place").getAsInt();
            for (Player p : game.getRegisteredPlayers()) if (p.getId() == place) for (var c : p.getCardsIn(ZoneType.Battlefield)) {
                if (spots.containsKey(c.getId()) || !c.getName().equals(one.get("card").getAsString())) continue;
                spots.put(c.getId(), new Spot(p.getView(), c.getView(), Json.GSON.fromJson(one.get("at"), double[].class)));
                break;
            }
        }
    }

    // ---- Pace, pause and faults ----

    void onGameThread() {
        if (!Thread.currentThread().getName().startsWith("Game")) return;
        gameThreads.add(Thread.currentThread());
        if (breakNext) throw new IllegalStateException("Broken on purpose by a test");
    }

    /** Waits after a step of an AI. A pause holds at the very next step, also one that moves no card, like going to the next phase. */
    void hold(boolean moved) {
        if (!(moved && pace > 0 || paused) || match.getGame() == null || humansMove()) return;
        try {
            if (moved) Thread.sleep(pace);
            while (paused && !stopped) Thread.sleep(50);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }

    /** How long to wait after each step of an AI, in milliseconds. */
    private void setPace(int millis) {
        pace = Math.max(0, Math.min(5000, millis));
    }

    /** Slow down only for what the AIs do; what a human does should feel immediate. */
    private boolean humansMove() {
        GameView view = host().gui.getGameView();
        if (view == null || !(Thread.currentThread().getName().startsWith("Game"))) return true;
        StackItemView top = view.peekStack();
        PlayerView who = top != null ? top.getActivatingPlayer() : view.getPlayerTurn();
        return humans.stream().anyMatch(s -> s.me != null && s.me.equals(who));
    }

    /** What only the host may do. Returns null, or why it did not work. */
    String hostAct(String kind, JsonObject request) {
        switch (kind) {
            case "pace" -> {
                setPace(Json.num(request, "millis", pace));
                Settings.put("pace", request.get("millis"));
            }
            case "sound" -> Settings.put("sound", request.get("on"));
            case "pause" -> {
                paused = Json.num(request, "on", 0) == 1;
                synchronized (this) {
                    humans.forEach(Seat::refresh);
                }
            }
            // Only for practice games: how the table takes a fault in Forge.
            case "break" -> {
                if (System.getenv("VC_PORT") == null) return "Unknown action: break";
                breakNext = true;
            }
            case "chime" -> {
                String script = System.getenv("VC_CHIME");
                if (script == null) return "No chime is set up";
                try {
                    new ProcessBuilder(script).redirectErrorStream(true).redirectOutput(ProcessBuilder.Redirect.DISCARD).start();
                } catch (IOException e) {
                    return "The chime could not be played: " + e.getMessage();
                }
            }
            default -> {
                return "Unknown action: " + kind;
            }
        }
        return null;
    }

    private synchronized void tick() {
        if (stopped) return;
        // A token's picture was found. Nothing else may happen for a long while, so name it now.
        if (!restoring && picturesFound != images.found()) {
            picturesFound = images.found();
            humans.forEach(Seat::publish);
        }
        for (Seat s : humans) {
            // The game that is only there to be replaced: whoever begins, and keep every hand.
            if (restoring || s.out && !over()) s.answerAlone();
            if (!restoring) s.tick();
        }
        if (!restoring && ++ticks % 4 == 0) watchForge();
    }

    /** A fault inside Forge ends the thread that plays the game. Nothing would ever happen again, so say it. */
    private void watchForge() {
        GameView view = host().gui.getGameView();
        if (crashed || gameThreads.isEmpty() || view == null || view.isGameOver()) return;
        for (Thread thread : gameThreads) {
            for (StackTraceElement at : thread.getStackTrace()) {
                if (at.getClassName().startsWith("forge.game.") || at.getClassName().startsWith("forge.gamemodes.match.HostedMatch")) {
                    still = 0;
                    return;
                }
            }
        }
        if (++still < 3) return;
        crashed = true;
        System.err.println("Forge stopped playing this game, see the fault above.");
        boolean saved = saved();
        humans.forEach(s -> s.crashed(saved));
        tell("Forge ran into a fault. This game cannot go on.");
    }

    /** Letters and digits that cannot be guessed. */
    static String token(int length) {
        String letters = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789";
        var out = new StringBuilder();
        for (int i = 0; i < length; i++) out.append(letters.charAt(RANDOM.nextInt(letters.length())));
        return out.toString();
    }
}
