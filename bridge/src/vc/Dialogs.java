package vc;

import forge.game.GameEntityView;
import forge.game.card.CardView;
import forge.game.player.DelayedReveal;
import forge.gamemodes.net.event.GuiGameEvent;
import forge.gui.interfaces.IGuiGame;
import forge.util.FSerializableFunction;

import java.util.*;
import java.util.function.Function;

/** Turns Forge's blocking questions into one simple kind of question the table can show, and back. */
final class Dialogs {
    /** What the table is asked: pick between min and max of these options, in order. */
    record Question(String title, int min, int max, List<Object> options, Function<Object, String> label, boolean ordered) {}

    /** Shows a question and waits. Returns the chosen option numbers, or null if the game was stopped. */
    interface Asker {
        List<Integer> ask(Question question);

        /** Asks for typed text. */
        String askText(String title, String initial, boolean numeric);

        void say(String line);
    }

    private final Asker asker;

    Dialogs(Asker asker) {
        this.asker = asker;
    }

    @SuppressWarnings("unchecked")
    Object answer(GuiGameEvent event) {
        Object[] a = event.getObjects();
        return switch (event.getMethod()) {
            case getAbilityToPlay -> {
                var abilities = (List<Object>) a[1];
                if (abilities.size() == 1) yield abilities.get(0);
                yield one("Choose an ability of " + a[0], abilities, Object::toString, true);
            }
            case showConfirmDialog -> yesNo(text(a[1], a[0]), (String) a[2], (String) a[3], (Boolean) a[4]);
            case confirm -> {
                var labels = (List<String>) a[3];
                String yes = labels != null && labels.size() > 0 ? labels.get(0) : "Yes";
                String no = labels != null && labels.size() > 1 ? labels.get(1) : "No";
                yield yesNo((a[0] == null ? "" : a[0] + ": ") + a[1], yes, no, (Boolean) a[2]);
            }
            case showOptionDialog -> {
                var options = (List<Object>) a[3];
                if (options == null || options.isEmpty()) yield a[4];
                var picked = asker.ask(new Question(text(a[1], a[0]), 1, 1, options, String::valueOf, false));
                yield picked == null || picked.isEmpty() ? a[4] : picked.get(0);
            }
            case showInputDialog -> {
                var options = (List<Object>) a[4];
                if (options != null && !options.isEmpty()) yield one(text(a[1], a[0]), options, String::valueOf, true);
                yield asker.askText(text(a[1], a[0]), a[3] == null ? "" : (String) a[3], (Boolean) a[5]);
            }
            case getChoices -> {
                var choices = (List<Object>) a[3];
                var display = (FSerializableFunction<Object, String>) a[5];
                if ((Integer) a[1] < 0 && (Integer) a[2] < 0) {
                    // Nothing to choose: Forge is only showing cards. Its list of cards the AIs play badly
                    // is left out, because it would tell you what is in their decks.
                    if (!String.valueOf(a[0]).startsWith("AI can't play"))
                        asker.say(a[0] + ": " + String.join(", ", choices.stream().map(String::valueOf).toList()));
                    yield new ArrayList<>();
                }
                int max = (Integer) a[2] < 0 ? choices.size() : (Integer) a[2];
                yield many((String) a[0], Math.max(0, (Integer) a[1]), max, choices,
                        display == null ? String::valueOf : display::apply, false);
            }
            case chooseSingleEntityForEffect -> {
                reveal((DelayedReveal) a[2]);
                yield one((String) a[0], (List<Object>) a[1], String::valueOf, (Boolean) a[3]);
            }
            case chooseEntitiesForEffect -> {
                reveal((DelayedReveal) a[4]);
                yield many((String) a[0], (Integer) a[2], (Integer) a[3], (List<Object>) a[1], String::valueOf, false);
            }
            case order -> order((String) a[0], (String) a[1], (Integer) a[2], (Integer) a[3],
                    (List<Object>) a[4], (List<Object>) a[5]);
            case manipulateCardList -> arrange((String) a[0], (Iterable<CardView>) a[1], (Iterable<CardView>) a[2],
                    (Boolean) a[3], (Boolean) a[4]);
            case assignCombatDamage -> combatDamage((CardView) a[0], (List<CardView>) a[1], (Integer) a[2],
                    (GameEntityView) a[3], (Boolean) a[4]);
            case assignGenericAmount -> amounts((CardView) a[0], (Map<Object, Integer>) a[1], (Integer) a[2],
                    (Boolean) a[3], (String) a[4]);
            default -> {
                asker.say("Unanswered question from Forge: " + event.getMethod());
                yield null;
            }
        };
    }

    private static String text(Object title, Object message) {
        return title == null || title.toString().isEmpty() ? String.valueOf(message) : title + "\n" + message;
    }

    private void reveal(DelayedReveal reveal) {
        if (reveal == null || reveal.getCards() == null) return;
        var names = new ArrayList<String>();
        reveal.getCards().forEach(c -> names.add(String.valueOf(c)));
        if (!names.isEmpty()) asker.say("Revealed: " + String.join(", ", names));
    }

    private boolean yesNo(String title, String yes, String no, boolean fallback) {
        var picked = asker.ask(new Question(title, 1, 1,
                List.of(yes == null ? "Yes" : yes, no == null ? "No" : no), String::valueOf, false));
        return picked == null || picked.isEmpty() ? fallback : picked.get(0) == 0;
    }

    private Object one(String title, List<Object> options, Function<Object, String> label, boolean optional) {
        var picked = asker.ask(new Question(title, optional ? 0 : 1, 1, options, label, false));
        return picked == null || picked.isEmpty() ? (optional ? null : options.get(0)) : options.get(picked.get(0));
    }

    private List<Object> many(String title, int min, int max, List<Object> options, Function<Object, String> label, boolean ordered) {
        int most = Math.min(max, options.size());
        int least = Math.min(min, most);
        if (most == 0) return new ArrayList<>();
        var picked = asker.ask(new Question(title, least, most, options, label, ordered));
        var result = new ArrayList<>();
        if (picked == null) result.addAll(options.subList(0, least));
        else picked.forEach(i -> result.add(options.get(i)));
        return result;
    }

    /** Forge counts what may be left over; -1 means any number. */
    private Object order(String title, String top, int leftMin, int leftMax, List<Object> source, List<Object> chosen) {
        var all = new ArrayList<Object>();
        if (chosen != null) all.addAll(chosen);
        int already = all.size();
        if (source != null) all.addAll(source);
        int n = all.size();
        int min = leftMax >= 0 ? Math.max(0, n - leftMax) : 0;
        int max = leftMin >= 0 ? n - leftMin : n;
        if (n == 0) return new IGuiGame.OrderResult<>(new ArrayList<>(), false);
        if (n == 1 && min == 1) return new IGuiGame.OrderResult<>(all, false);
        String note = top == null || top.isEmpty() ? "" : "\n(first = " + top + ")";
        var picked = asker.ask(new Question(title + note, min, max, all, String::valueOf, true));
        var result = new ArrayList<Object>();
        if (picked == null) result.addAll(all.subList(0, Math.max(min, already)));
        else picked.forEach(i -> result.add(all.get(i)));
        return new IGuiGame.OrderResult<>(result, false);
    }

    /** Scry-like effects: first which cards go to the bottom, then the order on top. */
    private List<CardView> arrange(String title, Iterable<CardView> cards, Iterable<CardView> movable, boolean top, boolean bottom) {
        var rest = new ArrayList<CardView>();
        cards.forEach(rest::add);
        var free = new ArrayList<Object>();
        movable.forEach(free::add);
        rest.removeAll(free);
        List<Object> down = !bottom ? List.of()
                : top ? many(title + "\nWhich go to the BOTTOM? (first = lowest)", 0, free.size(), free, String::valueOf, true)
                : many(title + "\nOrder for the BOTTOM (first = lowest)", free.size(), free.size(), free, String::valueOf, true);
        free.removeAll(down);
        List<Object> up = free.size() < 2 ? free
                : many(title + "\nOrder on TOP (first = top)", free.size(), free.size(), free, String::valueOf, true);
        var result = new ArrayList<CardView>();
        up.forEach(c -> result.add((CardView) c));
        result.addAll(rest);
        for (int i = down.size() - 1; i >= 0; i--) result.add((CardView) down.get(i));
        return result;
    }

    /** Enough to kill each blocker in turn; what is left goes to the defender, or to the last blocker. */
    private Map<CardView, Integer> combatDamage(CardView attacker, List<CardView> blockers, int damage,
                                                GameEntityView defender, boolean anyOrder) {
        var result = new LinkedHashMap<CardView, Integer>();
        if (damage <= 0 || blockers.isEmpty()) return result;
        boolean deathtouch = attacker.getCurrentState().hasDeathtouch();
        int left = damage;
        for (CardView blocker : blockers) {
            int lethal = Math.max(0, deathtouch ? Math.min(1, blocker.getLethalDamage()) : blocker.getLethalDamage());
            int given = Math.min(left, lethal);
            if (given > 0) result.put(blocker, given);
            left -= given;
        }
        if (left > 0) {
            if (defender != null && attacker.getCurrentState().hasTrample()) result.put(null, left);
            else result.merge(blockers.get(blockers.size() - 1), left, Integer::sum);
        }
        asker.say("Damage from " + attacker + " was assigned automatically.");
        return result;
    }

    private Map<Object, Integer> amounts(CardView source, Map<Object, Integer> targets, int amount, boolean atLeastOne, String unit) {
        var options = new ArrayList<>(targets.keySet());
        var result = new LinkedHashMap<Object, Integer>();
        int left = amount;
        if (atLeastOne) for (Object o : options) if (left > 0) { result.put(o, 1); left--; }
        while (left > 0) {
            var open = new ArrayList<Object>();
            for (Object o : options) {
                Integer limit = targets.get(o);
                if (limit == null || limit <= 0 || result.getOrDefault(o, 0) < limit) open.add(o);
            }
            if (open.isEmpty()) break;
            int remaining = left;
            Object to = open.size() == 1 ? open.get(0)
                    : one((source == null ? "" : source + ": ") + "give 1 " + (unit == null ? "" : unit) + " to... (" + remaining + " left)",
                    open, o -> o + " [" + result.getOrDefault(o, 0) + "]", false);
            int step = open.size() == 1 ? (targets.get(to) == null || targets.get(to) <= 0 ? left : Math.min(left, targets.get(to) - result.getOrDefault(to, 0))) : 1;
            result.merge(to, step, Integer::sum);
            left -= step;
        }
        return result;
    }
}
