package vc;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import com.google.common.collect.HashMultiset;
import forge.StaticData;
import forge.card.CardStateName;
import forge.card.CardType;
import forge.card.ColorSet;
import forge.card.GamePieceType;
import forge.game.Game;
import forge.game.player.GameLossReason;
import forge.game.card.CardCopyService;
import forge.game.card.CardFactory;
import forge.game.card.CounterType;
import forge.game.spellability.SpellAbility;
import forge.item.IPaperCard;
import forge.item.PaperCard;
import forge.item.PaperToken;
import forge.game.GameEntity;
import forge.game.ability.AbilityFactory;
import forge.game.ability.AbilityKey;
import forge.game.GameStage;
import forge.game.GameState;
import forge.game.card.Card;
import forge.game.phase.PhaseType;
import forge.game.player.Player;
import forge.game.zone.ZoneType;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.*;

/**
 * Writes down a running game and puts it into a fresh one with the same players and decks.
 * Forge's own GameState does the cards; this adds what it leaves out and says what did not come back.
 */
final class Save {
    private static final List<ZoneType> ZONES = List.of(ZoneType.Library, ZoneType.Hand, ZoneType.Battlefield,
            ZoneType.Graveyard, ZoneType.Exile, ZoneType.Command);

    /** Only when nothing is waiting to resolve and nobody fights: Forge cannot write those down. */
    static boolean possible(Game game) {
        return !game.isGameOver() && game.getStack().isEmpty() && game.getPhaseHandler().getPhase() != null
                && (game.getPhaseHandler().is(PhaseType.MAIN1) || game.getPhaseHandler().is(PhaseType.MAIN2));
    }

    static JsonObject write(Game game) {
        var out = new JsonObject();
        var state = new GameState();
        state.initFromGame(game);
        var extra = new JsonObject();
        out.addProperty("state", complete(game, state.toString(), extra));
        out.add("extra", extra);
        var players = new JsonArray();
        for (Player p : game.getRegisteredPlayers()) {
            var one = new JsonObject();
            one.addProperty("name", p.getName());
            one.addProperty("lost", p.hasLost());
            one.addProperty("monarch", p.isMonarch());
            one.addProperty("initiative", p.hasInitiative());
            one.addProperty("blessing", p.hasBlessing());
            if (!p.hasLost()) for (Card c : p.getCardsIn(ZoneType.Command))
                if (c.getType().isDungeon() && script(c) != null) {
                    one.addProperty("dungeon", script(c));
                    one.addProperty("dungeonSet", c.getSetCode());
                    one.addProperty("room", c.getCurrentRoom());
                }
            var casts = new JsonObject();
            for (Card c : p.getCommanders()) casts.addProperty(printed(c), p.getCommanderCast(c));
            one.add("casts", casts);
            var hits = new JsonObject();
            for (Player from : game.getRegisteredPlayers())
                for (Card c : from.getCommanders()) hits.addProperty(from.getName() + "/" + printed(c), p.getCommanderDamage(c));
            one.add("hits", hits);
            players.add(one);
        }
        out.add("players", players);
        if (game.getDayTime() != null) out.addProperty("night", game.getDayTime());
        out.add("check", Json.GSON.toJsonTree(look(game)));
        return out;
    }

    /**
     * Forge writes a token as a few plain values, without its abilities, and a card that is a copy as itself. This
     * names what they were made from instead, and gives every such card a number to find it by afterwards.
     */
    private static String complete(Game game, String state, JsonObject extra) {
        var lines = new ArrayList<String>();
        // Exiled until something leaves the battlefield. Forge writes the exiled cards, but not that they come back.
        var away = new HashSet<Card>();
        for (Card host : game.getCardsIncludePhasingIn(ZoneType.Battlefield)) host.getUntilLeavesBattlefield().forEach(away::add);
        for (String line : state.split("\n")) {
            var head = java.util.regex.Pattern.compile("^p(\\d+)(battlefield|command|exile)=(.+)$", java.util.regex.Pattern.CASE_INSENSITIVE).matcher(line.trim());
            if (!head.matches()) {
                lines.add(line);
                continue;
            }
            Player p = game.getPlayers().get(Integer.parseInt(head.group(1))); // Forge counts those still in the game
            String place = head.group(2).toLowerCase(Locale.ROOT);
            boolean field = place.equals("battlefield");
            var entries = new ArrayList<>(List.of(head.group(3).split(";")));
            var cards = new ArrayList<Card>();
            for (Card c : game.getCardsIncludePhasingIn(field ? ZoneType.Battlefield : place.equals("exile") ? ZoneType.Exile : ZoneType.Command))
                if (c.getZone().getPlayer() == p && !c.isImmutable()) cards.add(c);
            if (cards.size() != entries.size()) throw new IllegalStateException("Forge wrote " + entries + " for " + cards);
            for (int i = entries.size() - 1; i >= 0; i--) {
                Card c = cards.get(i);
                if (!field) {
                    if (c.getType().isDungeon()) entries.remove(i);
                    else if ((away.contains(c) || c.isOnAdventure()) && !entries.get(i).contains("|Id:")) entries.set(i, entries.get(i) + "|Id:" + c.getId());
                    if (c.isOnAdventure()) {
                        var what = new JsonObject();
                        what.addProperty("adventure", true);
                        extra.add(String.valueOf(c.getId()), what);
                    }
                    continue;
                }
                boolean changed = c.isToken() || c.isCloned() || c.isBestowed();
                if (!changed && c.getChosenPlayer() == null && c.getChosenNumber() == null && c.getUntilLeavesBattlefield().isEmpty()) continue;
                var what = new JsonObject();
                if (!c.getUntilLeavesBattlefield().isEmpty()) {
                    var until = new JsonArray();
                    c.getUntilLeavesBattlefield().forEach(x -> until.add(x.getId()));
                    what.add("until", until);
                    what.addProperty("from", from(c).name());
                }
                if (c.getChosenPlayer() != null) what.addProperty("player", c.getChosenPlayer().getName());
                if (c.getChosenNumber() != null) what.addProperty("number", c.getChosenNumber());
                String entry = entries.get(i);
                String rest = entry.contains("|") ? entry.substring(entry.indexOf('|')) : "";
                if (c.isToken()) {
                    String made = script(c);
                    if (made != null) entry = "T:" + made + "|Set:" + c.getSetCode() + rest;
                    else if (c.getPaperCard() instanceof PaperCard card)
                        entry = card.getName() + "|Set:" + card.getEdition() + "|Art:" + card.getArtIndex() + rest;
                    else continue;
                    what.addProperty("token", true);
                }
                if (c.isCloned()) {
                    what.addProperty("copy", c.getName());
                    Card from = c.getCopiedPermanent();
                    if (from != null && script(from) != null) {
                        what.addProperty("copyToken", script(from));
                        what.addProperty("copySet", from.getSetCode());
                    }
                }
                if (changed && c.isCreature()) {
                    what.addProperty("power", c.getBasePower());
                    what.addProperty("toughness", c.getBaseToughness());
                }
                var counters = new JsonObject();
                c.getCounters().entrySet().forEach(e -> counters.addProperty(e.getElement().getName(), e.getCount()));
                what.add("counters", counters);
                if (c.isBestowed()) what.addProperty("bestowed", true);
                if (changed && c.getAttachedTo() != null) what.addProperty("on", c.getAttachedTo().getId());
                if (changed) what.addProperty("types", c.getCurrentState().getType().toString());
                what.addProperty("color", c.getCurrentState().getColor().getColor());
                if (!entry.contains("|Id:")) entry += "|Id:" + c.getId();
                extra.add(String.valueOf(c.getId()), what);
                entries.set(i, entry);
            }
            lines.add("p" + head.group(1) + head.group(2) + "=" + String.join(";", entries));
        }
        return String.join("\n", lines);
    }

    /** Where cards go that come back when this one leaves. */
    private static ZoneType from(Card host) {
        for (var t : host.getTriggers()) {
            SpellAbility sa = t.ensureAbility();
            for (; sa != null; sa = sa.getSubAbility())
                if ("UntilHostLeavesPlay".equals(sa.getParam("Duration")) && sa.hasParam("Origin"))
                    return sa.getParam("Origin").contains("Battlefield") ? ZoneType.Battlefield : ZoneType.smartValueOf(sa.getParam("Origin").split(",")[0]);
        }
        return ZoneType.Battlefield;
    }

    /** What is printed on a card, whatever it has become since. */
    private static String printed(Card c) {
        return c.getPaperCard() == null ? c.getName() : c.getPaperCard().getName();
    }

    /** The name of Forge's script for a token, or null if it was not made from one. */
    private static String script(Card c) {
        if (!(c.getPaperCard() instanceof PaperToken token)) return null;
        for (var e : StaticData.instance().getAllTokens().getRules().entrySet())
            if (e.getValue() == token.getRules()) return StaticData.instance().getAllTokens().getToken(e.getKey(), c.getSetCode()) == null ? null : e.getKey();
        return null;
    }

    @SuppressWarnings("unchecked")
    private static Map<Integer, Card> numbered(GameState state) {
        try {
            var field = GameState.class.getDeclaredField("idToCard");
            field.setAccessible(true);
            return (Map<Integer, Card>) field.get(state);
        } catch (ReflectiveOperationException e) {
            throw new IllegalStateException(e);
        }
    }

    private static void finish(Game game, Card c, JsonObject what, Map<Integer, Card> numbered) {
        if (what.has("adventure")) {
            // Forge does this itself while loading, and then wipes it when it fills the command zone.
            var play = AbilityFactory.getAbility("DB$ Effect | RememberObjects$ Self | StaticAbilities$ Play | ForgetOnMoved$ Exile | Duration$ Permanent", c);
            play.setSVar("Play", "Mode$ Continuous | MayPlay$ True | EffectZone$ Command | Affected$ Card.IsRemembered+nonAdventure"
                    + " | AffectedZone$ Exile | Description$ You may cast the card.");
            play.setActivatingPlayer(c.getOwner());
            play.resolve();
            Card spell = CardCopyService.getLKICopy(c); // exiled by its own other half
            spell.setState(CardStateName.Secondary, false);
            c.setExiledWith(spell);
            c.setExiledBy(c.getOwner());
            return;
        }
        if (what.has("token")) c.setGamePieceType(GamePieceType.TOKEN);
        if (what.has("copy")) {
            IPaperCard from = what.has("copyToken")
                    ? StaticData.instance().getAllTokens().getToken(what.get("copyToken").getAsString(), what.get("copySet").getAsString())
                    : StaticData.instance().getCommonCards().getCard(what.get("copy").getAsString());
            if (from != null) c.addCloneState(CardFactory.getCloneStates(CardFactory.getCard(from, c.getOwner(), game), c, new SpellAbility.EmptySa(c)), game.getNextTimestamp());
        }
        if (what.has("bestowed")) {
            c.animateBestow();
        } else if (what.has("types")) {
            // A copy can be "except it isn't legendary", or a black Zombie.
            if (!c.getCurrentState().getType().toString().equals(what.get("types").getAsString())) c.setType(CardType.parse(what.get("types").getAsString(), false));
            if (c.getCurrentState().getColor().getColor() != what.get("color").getAsByte()) c.setColor(ColorSet.fromMask(what.get("color").getAsInt()));
        }
        if (what.has("power") && (c.getBasePower() != what.get("power").getAsInt() || c.getBaseToughness() != what.get("toughness").getAsInt())) {
            c.setBasePower(what.get("power").getAsInt());
            c.setBaseToughness(what.get("toughness").getAsInt());
        }
        // Some could not be attached while loading, because they were not themselves yet.
        Card host = what.has("on") ? numbered.get(what.get("on").getAsInt()) : null;
        if (host != null && c.getAttachedTo() != host) c.attachToEntity(host, null, true);
        if (what.has("until")) {
            var back = new ArrayList<Card>();
            what.getAsJsonArray("until").forEach(id -> {
                Card away = numbered.get(id.getAsInt());
                if (away != null) back.add(away);
            });
            c.addUntilLeavesBattlefield(back);
            ZoneType to = ZoneType.valueOf(what.get("from").getAsString());
            c.addLeavesPlayCommand(() -> {
                for (Card away : back)
                    if (away.isInZone(ZoneType.Exile) && game.getCardState(away).equalsWithGameTimestamp(away))
                        game.getAction().moveTo(away.getOwner().getZone(to), away, null, AbilityKey.newMap());
            });
        }
        if (what.has("player")) for (Player p : game.getRegisteredPlayers()) if (p.getName().equals(what.get("player").getAsString())) c.setChosenPlayer(p);
        if (what.has("number")) c.setChosenNumber(what.get("number").getAsInt());
        var counters = HashMultiset.<CounterType>create();
        what.getAsJsonObject("counters").entrySet().forEach(e -> counters.add(CounterType.getType(e.getKey()), e.getValue().getAsInt()));
        c.setCounters(counters);
    }

    /** Runs on the game's own thread, before the first turn. Returns what is different from the game that was saved. */
    static List<String> read(Game game, JsonObject saved) {
        var players = new LinkedHashMap<String, JsonObject>();
        saved.getAsJsonArray("players").forEach(p -> players.put(p.getAsJsonObject().get("name").getAsString(), p.getAsJsonObject()));
        // Forge numbers the players in what it writes, so they have to sit as they did.
        if (!List.copyOf(players.keySet()).equals(game.getRegisteredPlayers().stream().map(Player::getName).toList()))
            throw new IllegalStateException("The players of the saved game sat in another order: " + players.keySet());
        // Whoever was out of the game is out again first: Forge counts only the players still in.
        for (Player p : new ArrayList<>(game.getRegisteredPlayers())) {
            if (players.get(p.getName()).get("lost").getAsBoolean()) p.loseConditionMet(GameLossReason.Conceded, null);
        }
        game.getAction().checkStateEffects(true);
        var state = new GameState();
        state.parse(saved.get("state").getAsString().lines().toList());
        // Forge looks for dead creatures and doubled legends while loading. Not before every card is itself again:
        // a game that counts as over is left alone.
        var stage = game.getAge();
        game.setAge(GameStage.GameOver);
        try {
            state.applyToGame(game);
        } finally {
            game.setAge(stage);
        }
        var numbered = numbered(state);
        saved.getAsJsonObject("extra").entrySet().forEach(e -> {
            Card c = numbered.get(Integer.parseInt(e.getKey()));
            if (c != null) finish(game, c, e.getValue().getAsJsonObject(), numbered);
        });
        var all = game.getRegisteredPlayers();
        // Forge gives a commander to whoever controls it. A stolen one still belongs to its owner.
        for (Player p : all)
            for (Card c : new ArrayList<>(p.getCommanders()))
                if (c.getOwner() != p) {
                    p.removeCommander(c);
                    c.getOwner().addCommander(c);
                    c.getOwner().createCommanderEffect();
                }
        for (Player p : all) {
            JsonObject one = players.get(p.getName());
            var casts = one.getAsJsonObject("casts");
            for (Card c : p.getCommanders())
                while (p.getCommanderCast(c) < Json.num(casts, printed(c), 0)) p.incCommanderCast(c);
            var hits = one.getAsJsonObject("hits");
            for (Player from : all)
                for (Card c : from.getCommanders()) {
                    int n = Json.num(hits, from.getName() + "/" + printed(c), 0);
                    if (n > 0) p.addCommanderDamage(c, n);
                }
            if (one.has("dungeon")) {
                var paper = StaticData.instance().getAllTokens().getToken(one.get("dungeon").getAsString(), one.get("dungeonSet").getAsString());
                Card dungeon = CardFactory.getCard(paper, p, game);
                dungeon.setGamePieceType(GamePieceType.DUNGEON);
                game.getAction().moveToCommand(dungeon, null);
                if (one.has("room")) dungeon.setCurrentRoom(one.get("room").getAsString());
            }
            if (one.get("monarch").getAsBoolean()) {
                p.createMonarchEffect(null);
                game.setMonarch(p);
            }
            if (one.get("initiative").getAsBoolean()) {
                p.createInitiativeEffect(null);
                game.setHasInitiative(p);
            }
            if (one.get("blessing").getAsBoolean()) p.setBlessing(true, null);
        }
        if (saved.has("night")) game.setDayTime(saved.get("night").getAsBoolean());
        game.getAction().checkStateEffects(true);
        var before = new TreeMap<String, String>();
        saved.getAsJsonObject("check").entrySet().forEach(e -> before.put(e.getKey(), e.getValue().getAsString()));
        return differences(before, look(game));
    }

    /** The differences in a few words for the player: which cards, not every detail. */
    static String tell(List<String> different) {
        var names = new LinkedHashSet<String>();
        for (String d : different) {
            String key = d.substring(0, Math.max(0, d.indexOf(": ")));
            var card = java.util.regex.Pattern.compile("^\\S.*? (?:Battlefield|Exile|Command) (.+) \\d+$").matcher(key);
            names.add(card.matches() ? card.group(1).replaceAll(" \\(\\d+\\)", "") : key);
        }
        var some = names.stream().limit(4).toList();
        return "Forge could not bring back everything about: " + String.join(", ", some) + (names.size() > 4 ? " and " + (names.size() - 4) + " more" : "") + ".";
    }

    static List<String> differences(Map<String, String> before, Map<String, String> now) {
        var out = new ArrayList<String>();
        var keys = new TreeSet<>(before.keySet());
        keys.addAll(now.keySet());
        for (String key : keys)
            if (!Objects.equals(before.get(key), now.get(key)))
                out.add(key + ": " + before.getOrDefault(key, "nothing") + " -> " + now.getOrDefault(key, "nothing"));
        return out;
    }

    /** Everything a player could notice, one line for each thing. */
    static Map<String, String> look(Game game) {
        var out = new TreeMap<String, String>();
        var phase = game.getPhaseHandler();
        out.put("turn", phase.getTurn() + " " + phase.getPlayerTurn() + " " + phase.getPhase());
        if (game.getDayTime() != null) out.put("night", String.valueOf(game.getDayTime()));
        for (Player p : game.getRegisteredPlayers()) {
            String who = p.getName() + " ";
            out.put(who + "life", p.hasLost() ? "out" : String.valueOf(p.getLife()));
            if (p.hasLost()) continue;
            out.put(who + "player", "counters " + counters(p) + ", lands " + p.getLandsPlayedThisTurn() + ", monarch " + p.isMonarch() + ", initiative "
                    + p.hasInitiative() + ", blessing " + p.hasBlessing() + ", ring " + p.getNumRingTemptedYou() + ", speed " + p.getSpeed()
                    + ", hand size " + p.getMaxHandSize() + ", mana " + p.getManaPool().totalMana());
            for (Card c : p.getCommanders()) out.put(who + "commander " + printed(c), "cast " + p.getCommanderCast(c) + " times");
            for (Player from : game.getRegisteredPlayers())
                for (Card c : from.getCommanders())
                    if (p.getCommanderDamage(c) > 0) out.put(who + "hit by " + printed(c), String.valueOf(p.getCommanderDamage(c)));
            for (ZoneType zone : ZONES) {
                var cards = new ArrayList<String>();
                for (Card c : p.getZone(zone).getCards(false)) cards.add(card(c, zone));
                if (zone == ZoneType.Library || zone == ZoneType.Graveyard) {
                    out.put(who + zone, String.join(" / ", cards));
                    continue;
                }
                // What lets you cast an adventure card is seen as "may be played" on the card itself.
                if (zone == ZoneType.Command) cards.removeIf(name -> name.contains("'s Adventure | ")
                        || p.getCardsIn(ZoneType.Exile).anyMatch(c -> c.isOnAdventure() && name.startsWith(c.getName() + " (")));
                Collections.sort(cards);
                var count = new HashMap<String, Integer>();
                for (String c : cards) {
                    String name = c.contains(" | ") ? c.substring(0, c.indexOf(" | ")) : c;
                    out.put(who + zone + " " + name + " " + count.merge(name, 1, Integer::sum), c);
                }
            }
        }
        return out;
    }

    private static String counters(GameEntity e) {
        var parts = new TreeSet<String>();
        e.getCounters().entrySet().forEach(x -> parts.add(x.getElement().getName() + " x" + x.getCount()));
        return parts.toString();
    }

    private static String card(Card c, ZoneType zone) {
        var out = new StringBuilder(c.getName());
        if (zone == ZoneType.Library || zone == ZoneType.Hand || zone == ZoneType.Graveyard) return out.toString();
        out.append(" | ").append(c.getCurrentStateName());
        if (c.isFaceDown()) out.append(", face down");
        if (c.isCommander()) out.append(", commander");
        if (!c.getCounters().isEmpty()) out.append(", counters ").append(counters(c));
        if (c.getCurrentRoom() != null && !c.getCurrentRoom().isEmpty()) out.append(", room ").append(c.getCurrentRoom());
        if (c.isOnAdventure()) out.append(", on adventure");
        if (c.isForetold()) out.append(", foretold");
        if (!c.mayPlay(c.getOwner()).isEmpty()) out.append(", may be played");
        if (c.getExiledWith() != null && c.getGame().getCardState(c.getExiledWith()).isInPlay()) out.append(", exiled with ").append(c.getExiledWith().getName());
        if (zone != ZoneType.Battlefield) return out.toString();
        if (c.getOwner() != c.getController()) out.append(", owned by ").append(c.getOwner().getName());
        if (c.isCreature()) out.append(", ").append(c.getNetPower()).append('/').append(c.getNetToughness());
        if (c.isTapped()) out.append(", tapped");
        if (c.isSick()) out.append(", sick");
        if (c.isPhasedOut()) out.append(", phased out");
        if (c.isToken()) out.append(", token");
        if (c.getDamage() > 0) out.append(", damage ").append(c.getDamage());
        if (c.getEntityAttachedTo() != null) out.append(", on ").append(c.getEntityAttachedTo().getName());
        if (!c.getUntilLeavesBattlefield().isEmpty()) out.append(", returns ").append(c.getUntilLeavesBattlefield().stream().map(Card::getName).sorted().toList());
        if (c.getClassLevel() > 1) out.append(", level ").append(c.getClassLevel());
        if (c.isMonstrous()) out.append(", monstrous");
        if (c.isRenowned()) out.append(", renowned");
        if (c.isSuspected()) out.append(", suspected");
        if (c.isRingBearer()) out.append(", ring bearer");
        if (c.isGoaded()) out.append(", goaded");
        if (!c.getUnlockedRooms().isEmpty()) out.append(", rooms ").append(c.getUnlockedRooms());
        if (!c.getChosenType().isEmpty()) out.append(", type ").append(c.getChosenType());
        if (c.hasChosenColor()) out.append(", color ").append(c.getChosenColors());
        if (!c.getNamedCard().isEmpty()) out.append(", names ").append(c.getNamedCard());
        if (c.getChosenPlayer() != null) out.append(", chosen ").append(c.getChosenPlayer().getName());
        if (c.getChosenNumber() != null) out.append(", number ").append(c.getChosenNumber());
        var words = new TreeSet<String>();
        c.getKeywords().forEach(k -> words.add(k.getOriginal()));
        out.append(", ").append(c.getType()).append(", ").append(c.getColor()).append(", ").append(words);
        out.append(", ").append(c.getSpellAbilities().size()).append(" abilities, ").append(c.getTriggers().size()).append(" triggers");
        return out.toString();
    }

    // ---- The file: one game, the last one ----

    private static final Path FILE = Path.of(System.getProperty("vc.save", "save.json"));

    /** What the menu tells about the saved game, or null if there is none. */
    static synchronized Map<String, Object> summary() {
        try {
            JsonObject all = load();
            var out = new LinkedHashMap<String, Object>();
            out.put("turn", all.get("turn").getAsInt());
            out.put("when", all.get("when").getAsLong());
            out.put("deck", all.getAsJsonArray("decks").get(0).getAsJsonObject().get("name").getAsString());
            var friends = friends(all);
            if (!friends.isEmpty()) out.put("friends", friends);
            return out;
        } catch (IOException | RuntimeException e) {
            return null;
        }
    }

    /** The other humans who are still in the saved game. */
    static List<String> friends(JsonObject saved) {
        var out = new ArrayList<String>();
        if (!saved.has("humans")) return out;
        var states = saved.getAsJsonObject("game").getAsJsonArray("players");
        for (var h : saved.getAsJsonArray("humans")) {
            int i = h.getAsInt();
            if (i > 0 && !states.get(i).getAsJsonObject().get("lost").getAsBoolean()) out.add(saved.getAsJsonArray("names").get(i - 1).getAsString());
        }
        return out;
    }

    static synchronized JsonObject load() throws IOException {
        return JsonParser.parseString(Files.readString(FILE)).getAsJsonObject();
    }

    /** The old file stays until the new one is complete. */
    static synchronized void store(JsonObject all) throws IOException {
        Path next = FILE.resolveSibling(FILE.getFileName() + ".new");
        Files.writeString(next, Json.GSON.toJson(all));
        Files.move(next, FILE, StandardCopyOption.REPLACE_EXISTING);
    }

    /** A game that was played to its end is not offered again. */
    static synchronized boolean has(String game) {
        try {
            return load().get("id").getAsString().equals(game);
        } catch (IOException | RuntimeException e) {
            return false;
        }
    }

    static synchronized void finished(String game) {
        try {
            if (load().get("id").getAsString().equals(game)) Files.delete(FILE);
        } catch (IOException | RuntimeException e) {
            // There is none.
        }
    }

    private Save() {}
}
