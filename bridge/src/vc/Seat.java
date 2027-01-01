package vc;

import com.google.gson.JsonObject;
import forge.card.CardStateName;
import forge.game.GameEntityView;
import forge.game.GameView;
import forge.game.card.CardView;
import forge.game.event.GameEvent;
import forge.game.event.GameEventPlayerControl;
import forge.game.phase.PhaseType;
import forge.game.keyword.Keyword;
import forge.game.player.PlayerView;
import forge.game.spellability.StackItemView;
import forge.game.zone.ZoneType;
import forge.gamemodes.match.Selection;
import forge.gamemodes.match.YieldController;
import forge.gamemodes.net.IRemote;
import forge.gamemodes.net.ProtocolGuiGame;
import forge.gamemodes.net.event.GuiGameEvent;
import forge.gamemodes.net.event.IdentifiableNetEvent;
import forge.gamemodes.net.event.NetEvent;
import forge.gui.FThreads;
import forge.player.PlayerControllerHuman;
import forge.trackable.TrackableObject;

import java.util.*;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;

/**
 * One human's seat in a game: a picture of what this player may see, the question Forge asks them, and what they do.
 * Handles are random for each seat, so two players cannot find out about a hidden card by comparing theirs.
 */
final class Seat implements IRemote, Dialogs.Asker {
    private static final Set<String> LOGGED = Set.of("GAME_OUTCOME", "TURN", "MULLIGAN", "DAMAGE", "LIFE", "LAND",
            "COMBAT", "STACK_ADD", "STACK_RESOLVE", "EFFECT_REPLACED", "INFORMATION");
    /** Only for tests: sees what each player has been sent, after every update. */
    interface Watcher {
        void sent(Seat seat, GameView view, Map<Integer, String> handles, Collection<Entry> cards, String header);
    }

    static volatile Watcher watcher;

    private static final Set<String> HOST_ONLY = Set.of("pace", "pause", "sound", "chime", "break");

    /** An open question with fixed options. */
    private record Dialog(int id, Dialogs.Question question, String text, boolean numeric, CompletableFuture<Object> answer) {}

    record Entry(long version, String json) {}

    private final Match match;
    /** 0 to 3, the same for everybody. The host has 0. */
    final int place;
    final ProtocolGuiGame gui;
    volatile PlayerView me;
    /** This player gave up or was sent away. Their questions are answered for them until Forge has taken them out. */
    volatile boolean out;
    /** Short names of the pictures this player has been shown. */
    final Set<String> pictures = ConcurrentHashMap.newKeySet();

    // Everything below is guarded by the match.
    private long version;
    private String header = "";
    private final Map<Integer, String> handles = new HashMap<>();
    private final Map<String, CardView> byHandle = new HashMap<>();
    private final Map<String, Entry> cards = new LinkedHashMap<>();
    private final Map<String, Map<String, Object>> shown = new HashMap<>();
    private final Map<String, Long> gone = new HashMap<>();
    private final List<Entry> log = new ArrayList<>();
    private final List<Entry> said = new ArrayList<>();
    private int logRead;
    // Capture public plays before a later state can replace them between polls.
    private final List<Entry> plays = new ArrayList<>();
    private Set<Object> stackKeys = new HashSet<>();
    private Set<String> field = new HashSet<>();
    private long playNumber;

    private void snapshot(long v, Map<String,Object> item, Map<String,Object> card, String kind) {
        var event = new LinkedHashMap<>(item);
        event.put("event", ++playNumber);
        event.put("kind", kind);
        if (card != null && !Boolean.TRUE.equals(card.get("down")) &&
                Set.of("stack","battlefield","graveyard","command","exile").contains(card.get("zone")))
            event.put("card", card);
        plays.add(new Entry(v, Json.GSON.toJson(event)));
        if (plays.size() > 96) plays.remove(0);
    }
    private String promptText = "";
    private String[] labels = {"", ""};
    private boolean[] enabled = {false, false};
    private Object input;
    private int promptId;
    private int savedPrompt = -1;
    private boolean answered;
    /** Whether Forge waits for this player. */
    boolean asked;
    private long settled;
    private Map<String, Object> top = new LinkedHashMap<>();
    private Map<PlayerView, Integer> lastSeats = Map.of();
    private Dialog dialog;
    /** Cards the open question offers that are not on the table, such as the top of your library. */
    private final Map<String, CardView> offered = new LinkedHashMap<>();
    private int offeredFor = -1;
    private String motion = "";
    private int failures;
    private int alone;
    private final Map<String, JsonObject> done = new LinkedHashMap<>();

    Seat(Match match, int place) {
        this.match = match;
        this.place = place;
        gui = new Gui();
    }

    /**
     * Forge's own interface for a player without a window, without the packets it makes for other copies of Forge. They
     * are not needed here, and when two threads ask for them at the same moment, which more humans make more likely,
     * Forge's thread ends with a fault and the game with it.
     */
    private final class Gui extends ProtocolGuiGame {
        Gui() {
            super(Seat.this);
        }

        @Override
        public void updateGameView() { }

        @Override
        public void sendFullState() { }

        @Override
        public void handleGameEvents(List<GameEvent> events) {
            for (GameEvent event : events) {
                // Somebody plays another player's turn (Mindslaver).
                if (!(event instanceof GameEventPlayerControl e) || e.player() == null) continue;
                PlayerView master = e.newLobbyPlayerName() == null ? null : e.player().getMindSlaveMaster();
                setGameController(e.player(), master != null && e.newControllerIsHuman() && isLocalPlayer(master) ? getGameController(master) : null);
            }
            if (match.stopped) return;
            match.onGameThread();
            step();
        }
    }

    /** Whether the game may be written down now, before the open question is shown. */
    boolean mayBeSaved() {
        if (out || answered || dialog != null || savedPrompt == promptId || !inputKind().equals("InputPassPriority")) return false;
        GameView view = gui.getGameView();
        if (view == null || !me.equals(view.getPlayerTurn()) || view.getPhase() != PhaseType.MAIN1 && view.getPhase() != PhaseType.MAIN2
                || view.peekStack() != null) return false;
        savedPrompt = promptId;
        settled = System.nanoTime() + 1_000_000_000L; // the question waits for this, but never longer
        return true;
    }

    Object input() {
        return input;
    }

    void saved(Object expected) {
        if (input == expected) settled = System.nanoTime();
        settle(settled);
    }

    /** Forgets what was said while a saved game was put back. */
    void clearLog() {
        logRead = gui.getGameView().getGameLog().getAllEntries().size();
        log.clear();
    }

    // ---- What Forge tells us ----

    @Override
    public void send(NetEvent event) {
        if (match.stopped) return;
        match.onGameThread();
        var call = (GuiGameEvent) event;
        Object[] a = call.getObjects();
        synchronized (match) {
            switch (call.getMethod()) {
                case openView -> me = ((Iterable<PlayerView>) a[0]).iterator().next();
                case showPromptMessage -> {
                    if (!mine(a[0])) return;
                    refreshInput();
                    promptText = String.valueOf(a[1]);
                }
                case updateButtons -> {
                    if (!mine(a[0])) return;
                    labels = new String[] {String.valueOf(a[1]), String.valueOf(a[2])};
                    enabled = new boolean[] {(Boolean) a[3], (Boolean) a[4]};
                    answered = false;
                    refreshInput();
                }
                case awaitNextInput -> {
                    promptText = "";
                    enabled = new boolean[] {false, false};
                }
                case message, showErrorDialog -> {
                    answered = false;
                    if (!match.restoring) say(String.valueOf(a[0]));
                }
                default -> { }
            }
        }
        step();
    }

    /** Something happened: show it, then wait or go on. */
    private void step() {
        boolean moved;
        synchronized (match) {
            moved = publish();
            // Everybody sees a step at the same time, and it is waited for once, not once for each player.
            if (moved) match.publishOthers(this);
        }
        match.hold(moved);
        if (match.autoPay) payIfPossible();
    }

    private boolean mine(Object player) {
        return me != null && me.equals(player);
    }

    PlayerControllerHuman controller() {
        return me == null ? null : (PlayerControllerHuman) gui.getGameController(me);
    }

    private void refreshInput() {
        var controller = controller();
        Object now = controller == null ? null : controller.getInputProxy().getInput();
        if (now != input) {
            input = now;
            promptId++;
            answered = false;
            promptText = "";
        }
        // Forge sends a question in pieces (text, buttons, payment check). Show it once it is complete.
        boolean checkingCost = match.autoPay && inputKind().startsWith("InputPayMana") && labels[0].equals("Auto") && !enabled[0];
        long delay = checkingCost ? 700 : 40;
        settled = System.nanoTime() + delay * 1_000_000;
        long due = settled;
        Match.CLOCK.schedule(() -> settle(due), delay + 1, TimeUnit.MILLISECONDS);
    }

    /** Sends the open question again without touching the cards, which Forge may be changing. */
    void settle(long due) {
        synchronized (match) {
            if (match.stopped || settled != due || top.isEmpty()) return;
            noticeNewInput();
            if (match.save(this)) return;
            top.put("prompt", prompt(lastSeats));
            headerChanged();
            match.askedChanged();
        }
    }

    /** Sends the general part again if it is not what the player has. */
    private void headerChanged() {
        String next = Json.GSON.toJson(top);
        if (next.equals(header)) return;
        header = next;
        version++;
        match.notifyAll();
    }

    /** What is the same for all: who is asked, who is connected, whether the host paused. */
    void refresh() {
        if (top.isEmpty()) return;
        noticeNewInput();
        top.put("prompt", prompt(lastSeats));
        top.put("waiting", match.waiting(place));
        top.put("paused", match.paused);
        if (top.get("players") instanceof List<?> players)
            for (int i = 0; i < players.size(); i++) {
                @SuppressWarnings("unchecked") var one = (Map<String, Object>) players.get(i);
                one.put("connected", match.connected[(place + i) % players.size()]);
            }
        headerChanged();
    }

    /** The game cannot go on. */
    void crashed(boolean saved) {
        if (top.isEmpty()) return;
        top.put("crashed", true);
        top.put("saved", saved);
        headerChanged();
    }

    /** Four times a second. */
    void tick() {
        if (match.stopped || top.isEmpty() || System.nanoTime() < settled) return;
        settle(settled);
    }

    String inputKind() {
        // Forge often uses unnamed variants of its questions; the named parent says what it is.
        Class<?> type = input == null ? null : input.getClass();
        while (type != null && type.getSimpleName().isEmpty()) type = type.getSuperclass();
        return type == null ? "" : type.getSimpleName();
    }

    /** Forge can announce a question just before it becomes the current one, so look again. */
    private void noticeNewInput() {
        var controller = controller();
        Object now = controller == null ? null : controller.getInputProxy().getInput();
        if (now == input) return;
        input = now;
        promptId++;
        answered = false;
    }

    /** Presses Forge's own "Auto" button when it says the cost can be paid. */
    private void payIfPossible() {
        synchronized (match) {
            if (!inputKind().startsWith("InputPayMana") || !enabled[0] || answered || !labels[0].equals("Auto")) return;
            answered = true;
        }
        var controller = controller();
        FThreads.invokeInEdtLater(controller::selectButtonOk);
    }

    @Override
    public Object sendAndWait(IdentifiableNetEvent event) {
        return match.stopped ? null : new Dialogs(this).answer((GuiGameEvent) event);
    }

    @Override
    public List<Integer> ask(Dialogs.Question question) {
        @SuppressWarnings("unchecked") var picked = (List<Integer>) open(question, null, false);
        return picked;
    }

    @Override
    public String askText(String title, String initial, boolean numeric) {
        return (String) open(new Dialogs.Question(title, 0, 0, List.of(), String::valueOf, false), initial, numeric);
    }

    private Object open(Dialogs.Question question, String text, boolean numeric) {
        var answer = new CompletableFuture<>();
        synchronized (match) {
            if (match.stopped) return null;
            if (match.restoring || out) return text != null ? text.isEmpty() ? null : text
                    : new ArrayList<>(java.util.stream.IntStream.range(0, question.min()).boxed().toList());
            dialog = new Dialog(++promptId, question, text, numeric, answer);
            publish();
        }
        try {
            return answer.get();
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            return null;
        } catch (ExecutionException e) {
            return null;
        } finally {
            synchronized (match) {
                dialog = null;
                promptId++;
                publish();
            }
        }
    }

    @Override
    public void say(String line) {
        synchronized (match) {
            log.add(new Entry(version + 1, line));
            version++;
            match.notifyAll();
        }
    }

    /** What a player says to everybody. */
    void said(int from, String name, String text) {
        synchronized (match) {
            var one = new LinkedHashMap<String, Object>();
            one.put("place", from);
            one.put("name", name);
            one.put("text", text);
            said.add(new Entry(version + 1, Json.GSON.toJson(one)));
            if (said.size() > 100) said.remove(0);
            say(name + ": " + text);
        }
    }

    /** A picture that fails is sent again at the next step. It must never end the game. */
    boolean publish() {
        synchronized (match) {
            try {
                boolean moved = look();
                match.askedChanged();
                return moved;
            } catch (RuntimeException e) {
                if (failures++ < 5) e.printStackTrace();
                return false;
            }
        }
    }

    private boolean look() {
        GameView view = gui.getGameView();
        if (view == null || me == null || match.restoring) return false;
        long next = version + 1;
        boolean changed = false;
        var seats = view.getPlayers();
        var seatOf = new HashMap<PlayerView, Integer>();
        var order = new ArrayList<PlayerView>();
        // A player's number is their place at the table.
        for (int i = 0; i < seats.size(); i++) order.add(at(seats, place + i));
        for (int i = 0; i < order.size(); i++) seatOf.put(order.get(i), i);

        // Cards in hidden places lose their handle, so a card cannot be followed through a shuffle.
        for (PlayerView p : order) {
            forget(p.getLibrary());
            if (!p.equals(me)) for (CardView c : list(p.getHand())) if (!c.canBeShownTo(me)) forget(List.of(c));
        }

        var now = new LinkedHashMap<String, String>();
        var places = new StringBuilder();
        for (PlayerView p : order) {
            int seat = seatOf.get(p);
            add(now, places, list(p.getHand()), "hand", seat, seatOf, view, p.equals(me));
            add(now, places, list(p.getBattlefield()), "battlefield", seat, seatOf, view, true);
            add(now, places, list(p.getGraveyard()), "graveyard", seat, seatOf, view, true);
            add(now, places, list(p.getExile()), "exile", seat, seatOf, view, true);
            add(now, places, list(p.getCommand()), "command", seat, seatOf, view, true);
        }
        var stack = new ArrayList<Map<String, Object>>();
        for (StackItemView item : list(view.getStack())) {
            var entry = new LinkedHashMap<String, Object>();
            CardView source = item.getSourceCard();
            PlayerView who = item.getActivatingPlayer();
            entry.put("text", String.valueOf(item.getText()));
            entry.put("id", item.getId());
            entry.put("seat", who == null ? -1 : seatOf.getOrDefault(who, -1));
            entry.put("spell", !item.isAbility());
            if (source != null) {
                if (!item.isAbility())
                    add(now, places, List.of(source), "stack", who == null ? 0 : seatOf.getOrDefault(who, 0), seatOf, view, true);
                if (handles.containsKey(source.getId())) entry.put("h", handles.get(source.getId()));
            }
            var targets = new ArrayList<Object>();
            for (CardView t : list(item.getTargetCards())) if (handles.containsKey(t.getId())) targets.add(handles.get(t.getId()));
            for (PlayerView t : list(item.getTargetPlayers())) targets.add(seatOf.get(t));
            entry.put("targets", targets);
            stack.add(entry);
        }

        for (var e : now.entrySet()) {
            Entry old = cards.get(e.getKey());
            if (old == null || !old.json.equals(e.getValue())) {
                cards.put(e.getKey(), new Entry(next, e.getValue()));
                gone.remove(e.getKey());
                changed = true;
            }
        }
        for (var it = cards.keySet().iterator(); it.hasNext(); ) {
            String handle = it.next();
            if (!now.containsKey(handle)) {
                it.remove();
                shown.remove(handle);
                gone.put(handle, next);
                changed = true;
            }
        }

        var current = new HashSet<Object>();
        var lands = new HashSet<String>();
        for (var about : shown.values()) {
            if (!"battlefield".equals(about.get("zone"))) continue;
            String h = (String)about.get("h");
            lands.add(h);
            if (!header.isEmpty() && !field.contains(h) && "land".equals(about.get("kind"))
                    && !Boolean.TRUE.equals(about.get("down"))) {
                snapshot(next, Map.of("seat", about.get("seat"), "h", h), about, "land");
            }
        }
        field = lands;
        for (int i = stack.size()-1; i >= 0; i--) {
            var item = stack.get(i);
            Object id = item.get("id");
            current.add(id);
            if (!stackKeys.contains(id)) snapshot(next, item, shown.get(item.get("h")),
                    Boolean.TRUE.equals(item.get("spell")) ? "cast" : "ability");
        }
        stackKeys = current;
        match.finished(view);
        lastSeats = seatOf;
        top = header(view, order, seatOf, stack);
        String newHeader = Json.GSON.toJson(top);
        if (!newHeader.equals(header)) {
            header = newHeader;
            changed = true;
        }
        var entries = view.getGameLog().getAllEntries();
        for (; logRead < entries.size(); logRead++) {
            var entry = entries.get(logRead);
            if (LOGGED.contains(entry.type().name())) {
                log.add(new Entry(next, entry.message()));
                changed = true;
            }
        }
        if (changed) {
            version = next;
            match.notifyAll();
        }
        if (watcher != null) watcher.sent(this, view, handles, cards.values(), header);
        // A whole declaration is one beat, regardless of the number of creatures.
        // Without this, combat with no zone change could finish between client polls.
        var combat = view.getCombat();
        if (combat != null && combat.getNumAttackers() > 0) {
            places.append("|combat:").append(view.getPhase());
            for (CardView attacker : combat.getAttackers()) {
                var assigned = combat.getBlockers(attacker);
                var planned = combat.getPlannedBlockers(attacker);
                if ((assigned != null && !assigned.isEmpty()) || (planned != null && !planned.isEmpty())) {
                    places.append(":blocked");
                    break;
                }
            }
        }
        String newMotion = places + "|" + stack.size();
        boolean moved = !newMotion.equals(motion);
        motion = newMotion;
        return moved;
    }

    /** Who sits at this place. It may be counted on past the last one. */
    private static PlayerView at(Collection<PlayerView> players, int place) {
        for (PlayerView p : players) if (p.getId() == place % players.size()) return p;
        throw new IllegalStateException("Nobody sits at " + place);
    }

    static <T> List<T> list(Iterable<T> items) {
        var out = new ArrayList<T>();
        if (items != null) items.forEach(out::add);
        return out;
    }

    private void forget(Iterable<CardView> hidden) {
        for (CardView c : list(hidden)) {
            String handle = handles.remove(c.getId());
            if (handle != null) byHandle.remove(handle);
        }
    }

    private void add(Map<String, String> now, StringBuilder places, List<CardView> zone, String name, int seat,
                     Map<PlayerView, Integer> seatOf, GameView view, boolean known) {
        int index = 0;
        for (CardView c : zone) {
            if (name.equals("command") && !c.isCommander() && !c.isEmblem()) continue;
            boolean visible = c.canBeShownTo(me);
            // While a card is being played it can still be listed in the hand it is leaving.
            if (!known && (!visible || c.getZone() != ZoneType.Hand)) continue;
            String handle = handles.computeIfAbsent(c.getId(), k -> Match.token(8));
            byHandle.put(handle, c);
            places.append(handle).append(name.charAt(0)).append(seat).append(',');
            var about = describe(c, handle, name, seat, index++, seatOf, view, visible);
            shown.put(handle, about);
            now.put(handle, Json.GSON.toJson(about));
        }
    }

    private String picture(CardView.CardStateView state, String type, String text, String pt) {
        String address = match.images.url(state, state.getName(), type, text, pt);
        pictures.add(address.substring(address.lastIndexOf('/') + 1).replaceFirst("\\.\\w+$", ""));
        return address;
    }

    /** A card to choose that is not on the table: what it is, and its picture. Only for one you may see. */
    private void look(Map<String, Object> o, CardView c) {
        var state = c.getCurrentState();
        String type = String.valueOf(state.getType()), text = state.getOracleText() == null ? "" : state.getOracleText().replace("\\n", "\n");
        o.put("tip", type + "\n" + text);
        if (!c.isFaceDown() && state.getState() != CardStateName.FaceDown && !state.getName().isEmpty()) o.put("img", picture(state, type, text, ""));
    }

    private Map<String, Object> describe(CardView c, String handle, String zone, int seat, int index,
                                         Map<PlayerView, Integer> seatOf, GameView view, boolean visible) {
        var m = new LinkedHashMap<String, Object>();
        m.put("h", handle);
        m.put("zone", zone);
        m.put("seat", seat);
        m.put("owner", c.getOwner() == null ? seat : seatOf.getOrDefault(c.getOwner(), seat));
        m.put("i", index);
        var state = c.getCurrentState();
        boolean faceDown = !visible || c.isFaceDown() || state.getState() == CardStateName.FaceDown;
        boolean peek = faceDown && c.canFaceDownBeShownTo(me) && c.getAlternateState() != null;
        if (faceDown) {
            m.put("name", "Face-down card");
            m.put("down", true);
            if (peek) m.put("text", "You may look: " + c.getAlternateState().getName());
        } else {
            String type = String.valueOf(state.getType());
            String text = state.getOracleText() == null ? "" : state.getOracleText().replace("\\n", "\n");
            String cost = state.getManaCost() == null || state.isLand() ? "" : state.getManaCost().toString();
            String printedPt = state.isCreature() ? state.getPower() + "/" + state.getToughness() : "";
            m.put("name", state.getName());
            m.put("type", type);
            if (state.isLand()) m.put("basicLand", state.isBasicLand());
            m.put("text", (cost.isEmpty() ? "" : cost + "\n") + text);
            m.put("img", picture(state, type, text, c.isToken() ? printedPt : ""));
            // The other side is printed on the card, so whoever sees the card may see it.
            var other = c.isDoubleFacedCard() ? c.getAlternateState() : null;
            if (other != null && (other.getState() == CardStateName.Original || other.getState() == CardStateName.Backside))
                m.put("img2", picture(other, String.valueOf(other.getType()), other.getOracleText() == null ? "" : other.getOracleText().replace("\\n", "\n"), ""));
        }
        String kind = state.isCreature() ? "creature" : state.isLand() ? "land" : state.isPlaneswalker() ? "planeswalker" : "other";
        m.put("kind", kind);
        if (c.isCommander() && c.getOwner() != null) m.put("cmd", list(c.getOwner().getCommanders()).indexOf(c) + 1);
        if (c.isToken()) m.put("token", true);
        if (zone.equals("battlefield")) {
            if (state.isCreature()) m.put("pt", state.getPower() + "/" + state.getToughness());
            else if (state.isPlaneswalker()) m.put("pt", state.getLoyalty());
            if (c.isTapped()) m.put("tapped", true);
            if (c.isSick()) m.put("sick", true);
            if (c.getDamage() > 0) m.put("dmg", c.getDamage());
            CardView host = c.getAttachedTo();
            if (host != null && handles.containsKey(host.getId())) m.put("on", handles.get(host.getId()));
            var combat = view.getCombat();
            if (combat != null) {
                if (combat.isAttacking(c)) {
                    // Current abilities include effects granted or removed since the card was printed.
                    var traits = new ArrayList<String>();
                    if (state.hasKeyword(Keyword.DOUBLE_STRIKE)) traits.add("Double strike");
                    else if (state.hasKeyword(Keyword.FIRST_STRIKE)) traits.add("First strike");
                    if (state.hasTrample()) traits.add("Trample");
                    if (state.hasDeathtouch()) traits.add("Deathtouch");
                    if (state.hasKeyword(Keyword.FLYING)) traits.add("Flying");
                    if (state.hasKeyword(Keyword.MENACE)) traits.add("Menace");
                    if (state.hasKeyword(Keyword.LIFELINK)) traits.add("Lifelink");
                    if (!traits.isEmpty()) m.put("combatTraits", traits);
                    GameEntityView target = combat.getDefender(c);
                    if (c.isCommander() && target instanceof PlayerView defender)
                        m.put("priorCommanderDamage", defender.getCommanderDamage(c));
                    m.put("attacks", target instanceof PlayerView p ? String.valueOf(seatOf.get(p)) : String.valueOf(target));
                    if (target instanceof CardView card && card.getZone() == ZoneType.Battlefield)
                        m.put("defenderCard", handles.computeIfAbsent(card.getId(), k -> Match.token(8)));
                } else {
                    var blocking = new LinkedHashSet<String>();
                    for (CardView attacker : combat.getAttackers()) {
                        var blockers = combat.getPlannedBlockers(attacker);
                        var sure = combat.getBlockers(attacker);
                        if ((blockers != null && blockers.contains(c)) || (sure != null && sure.contains(c)))
                            blocking.add(handles.computeIfAbsent(attacker.getId(), k -> Match.token(8)));
                    }
                    if (!blocking.isEmpty()) {
                        m.put("blocks", blocking.iterator().next()); // older clients
                        m.put("blocking", blocking);
                    }
                }
            }
        }
        var counters = c.getCounters();
        if (counters != null && !counters.isEmpty()) {
            var parts = new ArrayList<String>();
            counters.entrySet().forEach(e -> parts.add(e.getElement().getName() + " x" + e.getCount()));
            Collections.sort(parts);
            m.put("counters", String.join(", ", parts));
        }
        double[] at = zone.equals("battlefield") ? match.spot(c) : null;
        if (at != null) m.put("at", at); // stays the last one, see arranged()
        return m;
    }

    private Map<String, Object> header(GameView view, List<PlayerView> order, Map<PlayerView, Integer> seatOf, Object stack) {
        var h = new LinkedHashMap<String, Object>();
        h.put("turn", view.getTurn());
        h.put("phase", view.getPhase() == null ? "" : view.getPhase().nameForUi);
        h.put("active", view.getPlayerTurn() == null ? -1 : seatOf.getOrDefault(view.getPlayerTurn(), -1));
        h.put("over", view.isGameOver());
        if (match.crashed) {
            h.put("crashed", true);
            h.put("saved", match.saved());
        }
        if (view.isGameOver()) h.put("winner", String.valueOf(view.getWinningPlayerName()));
        var players = new ArrayList<Object>();
        for (PlayerView p : order) {
            var m = new LinkedHashMap<String, Object>();
            int at = p.getId();
            m.put("name", p.getName());
            m.put("place", at);
            m.put("human", match.human(at));
            m.put("connected", match.connected[at]);
            m.put("life", p.getLife());
            m.put("hand", p.getZoneSize(ZoneType.Hand));
            m.put("library", p.getZoneSize(ZoneType.Library));
            m.put("lost", p.getHasLost());
            // Highest damage from one commander of each player, as that is what decides a loss.
            var damage = new int[order.size()];
            var tax = new ArrayList<Integer>();
            for (PlayerView from : order)
                for (CardView commander : list(from.getCommanders()))
                    damage[seatOf.get(from)] = Math.max(damage[seatOf.get(from)], p.getCommanderDamage(commander));
            for (CardView commander : list(p.getCommanders())) tax.add(2 * p.getCommanderCast(commander));
            m.put("damage", damage);
            m.put("tax", tax);
            var mana = new StringBuilder();
            String symbols = "WUBRGC";
            byte[] colors = {1, 2, 4, 8, 16, 32};
            for (int i = 0; i < 6; i++) mana.append(symbols.substring(i, i + 1).repeat(Math.max(0, p.getMana(colors[i]))));
            m.put("mana", mana.toString());
            var counters = p.getCounters();
            if (counters != null && !counters.isEmpty()) {
                var parts = new TreeMap<String, Integer>();
                counters.entrySet().forEach(e -> parts.put(e.getElement().getName(), e.getCount()));
                m.put("counters", parts);
            }
            players.add(m);
        }
        h.put("players", players);
        h.put("stack", stack);
        h.put("prompt", prompt(seatOf));
        h.put("waiting", match.waiting(place));
        h.put("paused", match.paused);
        return h;
    }

    private Map<String, Object> prompt(Map<PlayerView, Integer> seatOf) {
        var m = question(seatOf);
        asked = !"wait".equals(m.get("kind"));
        return m;
    }

    private Map<String, Object> question(Map<PlayerView, Integer> seatOf) {
        var m = new LinkedHashMap<String, Object>();
        m.put("id", promptId);
        if (dialog != null) {
            var q = dialog.question;
            m.put("text", q.title());
            if (dialog.text != null) {
                m.put("kind", "text");
                m.put("initial", dialog.text);
                m.put("numeric", dialog.numeric);
                return m;
            }
            m.put("kind", "choice");
            m.put("min", q.min());
            m.put("max", q.max());
            m.put("ordered", q.ordered());
            var options = new ArrayList<Object>();
            for (Object option : q.options()) {
                var o = new LinkedHashMap<String, Object>();
                o.put("label", q.label().apply(option));
                if (option instanceof CardView c) {
                    if (handles.containsKey(c.getId())) o.put("h", handles.get(c.getId()));
                    if (c.canBeShownTo(me)) look(o, c);
                } else if (option instanceof PlayerView p) o.put("seat", seatOf.getOrDefault(p, -1));
                options.add(o);
            }
            m.put("options", options);
            return m;
        }
        String kind = inputKind();
        boolean paying = match.autoPay && kind.startsWith("InputPayMana") && enabled[0] && labels[0].equals("Auto");
        boolean waiting = out || System.nanoTime() < settled || paying || kind.isEmpty() || kind.equals("InputLockUI") || (!enabled[0] && !enabled[1] && kind.equals("InputPassPriority"));
        m.put("kind", waiting || answered ? "wait" : kind.replaceFirst("^Input", ""));
        if (waiting || answered) return m;
        m.put("text", promptText);
        m.put("ok", enabled[0] ? labels[0] : "");
        m.put("cancel", enabled[1] ? labels[1] : "");
        Selection s = gui.getSelection();
        if (s != null) {
            m.put("pick", handlesOf(s.cards()));
            m.put("can", handlesOf(s.actionable()));
            m.put("chosen", handlesOf(s.chosen()));
            var targets = handlesOf(s.targets());
            for (TrackableObject t : s.targets()) if (t instanceof PlayerView p) targets.add(seatOf.get(p));
            m.put("targets", targets);
            var items = new ArrayList<Object>();
            for (TrackableObject t : s.targets()) {
                if (!(t instanceof StackItemView item)) continue;
                var o = new LinkedHashMap<String, Object>();
                o.put("item", item.getId());
                o.put("label", String.valueOf(item.getText()));
                o.put("on", s.chosen().contains(t));
                CardView source = item.getSourceCard();
                if (source != null && !item.isAbility() && handles.containsKey(source.getId())) o.put("h", handles.get(source.getId()));
                items.add(o);
            }
            m.put("items", items);
            if (offeredFor != promptId) {
                offered.clear();
                offeredFor = promptId;
            }
            var more = new ArrayList<Object>();
            var choices = new LinkedHashSet<TrackableObject>(s.cards());
            choices.addAll(s.targets());
            for (TrackableObject t : choices) {
                if (!(t instanceof CardView c) || handles.containsKey(c.getId())) continue;
                String handle = null;
                for (var e : offered.entrySet()) if (e.getValue().getId() == c.getId()) handle = e.getKey();
                if (handle == null) handle = Match.token(8);
                offered.put(handle, c);
                boolean seen = c.canBeShownTo(me);
                var o = new LinkedHashMap<String, Object>();
                o.put("h", handle);
                o.put("label", seen ? c.getCurrentState().getName() : "Hidden card");
                if (seen) look(o, c);
                o.put("on", s.chosen().contains(c));
                more.add(o);
            }
            m.put("more", more);
        }
        return m;
    }

    private List<Object> handlesOf(Collection<? extends TrackableObject> items) {
        var out = new LinkedHashSet<Object>();
        for (TrackableObject t : items)
            if (t instanceof CardView c && handles.containsKey(c.getId())) out.add(handles.get(c.getId()));
        return new ArrayList<>(out);
    }

    /** Everything newer than "after" as JSON. Waits up to "hold" seconds for something to happen. */
    String changes(long after, double hold) throws InterruptedException {
        long end = System.nanoTime() + (long) (hold * 1e9);
        synchronized (match) {
            while (version <= after && !match.stopped) {
                long left = (end - System.nanoTime()) / 1_000_000;
                if (left <= 0) break;
                match.wait(left);
            }
            var out = new StringBuilder("{\"game\":\"").append(match.id).append("\",\"v\":").append(version)
                    .append(",\"full\":").append(after == 0).append(",\"count\":").append(cards.size());
            if (version > after) {
                if (!header.isEmpty()) out.append(",\"state\":").append(header);
                var changed = cards.values().stream().filter(e -> e.version > after).map(Entry::json).toList();
                out.append(",\"cards\":[").append(String.join(",", changed)).append(']');
                var removed = gone.entrySet().stream().filter(e -> e.getValue() > after).map(Map.Entry::getKey).toList();
                out.append(",\"gone\":").append(Json.GSON.toJson(removed));
                var fresh = plays.stream().filter(e -> e.version > after).map(Entry::json).toList();
                out.append(",\"plays\":[").append(String.join(",", fresh)).append(']');
                var lines = log.stream().filter(e -> e.version > after).map(Entry::json).toList();
                out.append(",\"log\":").append(Json.GSON.toJson(lines.subList(Math.max(0, lines.size() - 30), lines.size())));
                var words = said.stream().filter(e -> e.version > after).map(Entry::json).toList();
                if (!words.isEmpty()) out.append(",\"said\":[").append(String.join(",", words)).append(']');
            }
            return out.append('}').toString();
        }
    }

    /** A card's own place on the table changed. Only looks: the card is not read again, as Forge may be changing it. */
    void arranged(CardView card, double[] at) {
        String handle = handles.get(card.getId());
        var about = handle == null ? null : shown.get(handle);
        if (about == null || !cards.containsKey(handle) || !"battlefield".equals(about.get("zone"))) return;
        if (at == null) about.remove("at");
        else about.put("at", at);
        String json = Json.GSON.toJson(about);
        if (json.equals(cards.get(handle).json)) return;
        cards.put(handle, new Entry(++version, json));
        match.notifyAll();
    }

    /** The card with this handle if it is on the battlefield under this player's control, otherwise null. */
    CardView own(String handle) {
        var about = shown.get(handle);
        return about != null && cards.containsKey(handle) && "battlefield".equals(about.get("zone")) && Integer.valueOf(0).equals(about.get("seat"))
                ? byHandle.get(handle) : null;
    }

    /** Lets go of an open question, so that Forge gets its default answer. */
    void letGo() {
        if (dialog != null) dialog.answer.complete(null);
    }

    /**
     * Answers for a player who is not there to do so: someone who gave up, or everybody while a saved game is dealt.
     * Takes whatever ends the question soonest.
     */
    void answerAlone() {
        if (dialog != null) {
            dialog.answer.complete(null);
            return;
        }
        var controller = controller();
        if (controller == null) return;
        noticeNewInput();
        if (input == null) return;
        // An answer that changed nothing: try again, and then the other button.
        boolean again = answered && ++alone % 8 == 0;
        if (answered && !again) return;
        if (again && enabled[1]) {
            FThreads.invokeInEdtLater(controller::selectButtonCancel);
            return;
        }
        Selection s = gui.getSelection();
        var choices = new ArrayList<TrackableObject>();
        if (s != null) {
            choices.addAll(s.targets());
            choices.addAll(s.cards());
            choices.removeAll(s.chosen());
        }
        if (enabled[0]) FThreads.invokeInEdtLater(controller::selectButtonOk);
        else if (!choices.isEmpty() && choices.get(0) instanceof PlayerView p) FThreads.invokeInEdtLater(() -> controller.selectPlayer(p, null));
        else if (!choices.isEmpty() && choices.get(0) instanceof CardView c) FThreads.invokeInEdtLater(() -> controller.selectCard(c, null, null));
        else if (enabled[1]) FThreads.invokeInEdtLater(controller::selectButtonCancel);
        else {
            var hand = list(me.getHand());
            if (!out || hand.isEmpty() || inputKind().equals("InputLockUI")) return;
            var any = hand.get(java.util.concurrent.ThreadLocalRandom.current().nextInt(hand.size()));
            FThreads.invokeInEdtLater(() -> controller.selectCard(any, null, null));
            return; // several may be needed
        }
        answered = true;
    }

    // ---- What the human does ----

    JsonObject intent(JsonObject request) {
        String key = Json.str(request, "id", "");
        synchronized (match) {
            if (!key.isEmpty() && done.containsKey(key)) return done.get(key);
        }
        var result = new JsonObject();
        String problem;
        try {
            problem = act(request);
        } catch (RuntimeException e) {
            e.printStackTrace();
            problem = place == 0 ? "The bridge failed: " + e : "That did not work";
        }
        result.addProperty("ok", problem == null);
        if (problem != null) result.addProperty("error", problem);
        synchronized (match) {
            if (!key.isEmpty()) {
                done.put(key, result);
                if (done.size() > 200) done.remove(done.keySet().iterator().next());
            }
        }
        return result;
    }

    /** Returns null if the action was handed to Forge, otherwise why not. */
    private String act(JsonObject request) {
        String kind = Json.str(request, "kind", "");
        int prompt = Json.num(request, "prompt", -1);
        if (HOST_ONLY.contains(kind)) return place == 0 ? match.hostAct(kind, request) : "Only the host can do that";
        PlayerControllerHuman controller = controller();
        if (controller == null) return "The game is still starting";
        CardView card = null;
        PlayerView player = null;
        StackItemView item = null;
        Object expected;
        synchronized (match) {
            if (gui.getGameView().isGameOver()) return "The game is over";
            if (me.getHasLost()) return "You are out of the game";
            if (kind.equals("concede")) {
                match.giveUp(this);
                return null;
            }
            if (out) return "You gave up";
            noticeNewInput();
            if (prompt != promptId) return "That question has already changed";
            if (dialog != null) return answerDialog(request);
            if (answered) return "Forge is working";
            expected = input;
            switch (kind) {
                case "ok" -> {
                    if (!enabled[0]) return "That button is not available";
                    answered = true;
                }
                case "cancel" -> {
                    if (!enabled[1]) return "That button is not available";
                    answered = true;
                }
                case "end_turn" -> {
                    if (!inputKind().equals("InputPassPriority")) return "Finish the current choice first";
                    answered = true;
                }
                case "card" -> {
                    card = byHandle.get(Json.str(request, "card", ""));
                    if (card == null && offeredFor == promptId) card = offered.get(Json.str(request, "card", ""));
                    if (card == null) return "That card is not there any more";
                }
                case "player" -> {
                    int seat = Json.num(request, "seat", -1);
                    var seats = gui.getGameView().getPlayers();
                    if (seat < 0 || seat >= seats.size()) return "No such player";
                    player = at(seats, place + seat);
                }
                case "stack" -> {
                    int wanted = Json.num(request, "item", -1);
                    for (TrackableObject t : gui.getSelection().targets())
                        if (t instanceof StackItemView i && i.getId() == wanted) item = i;
                    if (item == null) return "That can't be chosen now";
                }
                default -> {
                    return "Unknown action: " + kind;
                }
            }
        }
        switch (kind) {
            case "ok" -> later(controller, expected, controller::selectButtonOk);
            case "cancel" -> later(controller, expected, controller::selectButtonCancel);
            case "end_turn" -> later(controller, expected, () -> {
                YieldController.endTurn(controller, me);
                controller.selectButtonOk();
            });
            case "stack" -> {
                StackItemView chosen = item;
                later(controller, expected, () -> controller.selectStackItem(chosen));
            }
            case "player" -> {
                PlayerView chosen = player;
                later(controller, expected, () -> controller.selectPlayer(chosen, null));
            }
            default -> {
                CardView chosen = card;
                boolean priority;
                synchronized (match) {
                    priority = inputKind().equals("InputPassPriority");
                }
                if (priority && controller.getActivateDescription(chosen) == null)
                    return "You can't use " + chosen.getCurrentState().getName() + " right now";
                var accepted = new CompletableFuture<Boolean>();
                FThreads.invokeInEdtLater(() -> {
                    try {
                        accepted.complete(controller.getInputProxy().getInput() == expected
                                && controller.selectCard(chosen, null, null));
                    } catch (RuntimeException e) {
                        accepted.completeExceptionally(e);
                    }
                });
                // A card with several abilities opens a question first, so do not wait for long.
                try {
                    if (!accepted.get(400, TimeUnit.MILLISECONDS)) return "Forge does not allow that now";
                } catch (TimeoutException e) {
                    return null;
                } catch (ExecutionException | InterruptedException e) {
                    return "Forge could not do that: " + e.getMessage();
                }
            }
        }
        return null;
    }

    /** Runs an action only if Forge is still asking the question it was meant for. */
    private static void later(PlayerControllerHuman controller, Object expected, Runnable action) {
        FThreads.invokeInEdtLater(() -> {
            if (controller.getInputProxy().getInput() == expected) action.run();
        });
    }

    private String answerDialog(JsonObject request) {
        var q = dialog.question;
        if (dialog.text != null) {
            String text = Json.str(request, "text", dialog.text);
            // Forge's own thread reads this number: one that is too long would end the game.
            if (dialog.numeric && !text.matches("-?\\d{1,9}")) return "Enter a number";
            dialog.answer.complete(text);
            return null;
        }
        if (!request.has("picks")) return "Answer the open question first";
        var picked = new ArrayList<Integer>();
        String picks = Json.str(request, "picks", "");
        if (!picks.matches("(\\d{1,4}(,\\d{1,4})*)?")) return "That is not one of the choices";
        for (String part : picks.isEmpty() ? new String[0] : picks.split(",")) {
            int i = Integer.parseInt(part);
            if (i < 0 || i >= q.options().size() || picked.contains(i)) return "That is not one of the choices";
            picked.add(i);
        }
        if (picked.size() < q.min() || picked.size() > q.max()) return "Choose " + q.min() + " to " + q.max();
        dialog.answer.complete(picked);
        return null;
    }
}
