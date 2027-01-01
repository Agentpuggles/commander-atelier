package vc;

import forge.deck.Deck;
import forge.deck.DeckRecognizer;
import forge.deck.DeckRecognizer.TokenType;
import forge.deck.DeckSection;
import forge.game.GameType;
import forge.item.PaperCard;
import forge.model.FModel;

import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Turns a decklist in plain text (Moxfield, Archidekt, TappedOut, MTGGoldfish, Arena, MTGO...) into a Forge deck.
 * Forge's own reader names the cards and Forge's own rules decide whether the deck is legal. A card that Forge
 * does not know is reported, never replaced or left out.
 */
final class Lists {
    /** Either a legal deck, or a problem to show the player. */
    record Result(Deck deck, String name, List<String> notes, String problem) {}

    private record Line(PaperCard card, int count, int block) {}

    private static final Pattern HEADER = Pattern.compile("^(?://\\s*|#+\\s*|\\[)?\\s*(commanders?|companion|deck|main(?:board|deck)?"
            + "|side(?:board)?|maybe(?:board)?|considering|tokens?|about|attractions|stickers)\\s*(?:\\(\\d+\\))?\\]?\\s*:?\\s*$", Pattern.CASE_INSENSITIVE);
    private static final Pattern COUNTED = Pattern.compile("^(?:(?:SB|MB|CM)\\s*:\\s*)?\\d{1,2}x?\\s+\\S.*", Pattern.CASE_INSENSITIVE);
    /** The ways a line says "this one is the commander". */
    private static final Pattern MARKED = Pattern.compile("\\*(?:CMDR|Commander)\\*|\\(\\s*(?:CMDR|Commander)\\s*\\)", Pattern.CASE_INSENSITIVE);
    private static final Pattern CATEGORY = Pattern.compile("\\s\\[([^\\]]*)\\]\\s*$");

    private final DeckRecognizer reader = new DeckRecognizer();
    private final List<Line> main = new ArrayList<>();
    private final List<Line> side = new ArrayList<>();
    private final List<Line> command = new ArrayList<>();
    private final List<String> unknown = new ArrayList<>();
    private final List<String> notes = new ArrayList<>();
    private String title;

    static Result read(String text, String name, String commander) {
        // The word itself, typed in the Commander box, names nobody.
        return new Lists().run(text == null ? "" : text, name, commander == null || commander.trim().equalsIgnoreCase("commander") ? "" : commander.trim());
    }

    private Result run(String text, String name, String commander) {
        if (text.isBlank()) return fail("The list is empty. Copy your deck from Moxfield's Export menu and paste it here.");
        if (text.strip().matches("(?i)(https?://|www\\.)?\\S*\\.(com|net|gg)/\\S*"))
            return fail("That is a link. I can't read decks from links yet: use Export on the deck's page, copy the list, and paste that.");
        parse(text);
        if (!unknown.isEmpty()) {
            int shown = Math.min(8, unknown.size());
            return fail("Forge doesn't know " + (unknown.size() == 1 ? "this card" : "these cards") + ", so the deck was not added: "
                    + String.join(", ", unknown.subList(0, shown)) + (unknown.size() > shown ? " and " + (unknown.size() - shown) + " more" : "") + ".");
        }
        if (main.isEmpty() && command.isEmpty()) return fail("I found no cards in that text. It should have lines like \"1 Sol Ring\".");

        Deck deck = null;
        if (!commander.isEmpty()) {
            List<PaperCard> named = new ArrayList<>();
            for (String part : commander.split("\\s*(?:\\+|&)\\s*")) {
                PaperCard card = find(part);
                if (card == null) return fail("I can't find a commander called \"" + part + "\" in this deck.");
                named.add(card);
            }
            deck = build(named);
        } else if (!command.isEmpty()) {
            deck = build(command.stream().map(Line::card).toList());
        } else {
            for (List<PaperCard> guess : guesses()) {
                Deck attempt = build(guess);
                if (problem(attempt) == null) {
                    deck = attempt;
                    break;
                }
            }
            if (deck == null) {
                List<PaperCard> fits = legends().stream().filter(c -> problem(build(List.of(c))) == null).toList();
                if (fits.size() == 1) deck = build(fits);
                else if (fits.size() > 1) return fail("Which card is your commander? Type its name in the Commander box. It could be "
                        + String.join(", ", fits.stream().limit(6).map(PaperCard::getName).toList()) + ".");
            }
            if (deck == null) {
                int total = total(main);
                if (total == 100 && !guesses().isEmpty()) {
                    List<PaperCard> likely = guesses().get(0);
                    return fail("With " + String.join(" + ", likely.stream().map(PaperCard::getName).toList()) + " as commander, Forge says this deck "
                            + clean(problem(build(likely))) + " If that is not your commander, type the right name in the Commander box.");
                }
                return fail(total != 100 ? "The list has " + total + (total == 1 ? " card" : " cards") + ". A Commander deck needs exactly 100, with the commander."
                        : "I can't tell which card is your commander. Type its name in the Commander box and try again.");
            }
        }
        String problem = problem(deck);
        if (problem != null) {
            int total = deck.getMain().countAll() + deck.getCommanders().size();
            return fail(total != 100 && problem.startsWith("should have") ? "The deck has " + total + " cards with its commander. It needs exactly 100."
                    : "Forge says this deck " + clean(problem));
        }
        // Your table, your call: a banned card is pointed out, not refused.
        var format = FModel.getFormats().get("Commander");
        if (format != null) {
            List<String> banned = new ArrayList<>();
            deck.getAllCardsInASinglePool().forEach(c -> {
                if (format.getBannedCardNames().contains(c.getKey().getName())) banned.add(c.getKey().getName());
            });
            if (!banned.isEmpty()) notes.add(String.join(", ", banned) + (banned.size() == 1 ? " is" : " are") + " banned in Commander");
        }
        if (!side.isEmpty() && total(side) > 0) {
            int left = total(side) - (int) side.stream().filter(l -> isCommander(l)).count();
            if (left > 0) notes.add(left + " sideboard card" + (left == 1 ? " was" : "s were") + " left out");
        }
        String shown = name != null && !name.isBlank() ? name : title != null ? title
                : String.join(" + ", deck.getCommanders().stream().map(PaperCard::getName).toList());
        deck.setName(shown.trim());
        return new Result(deck, shown.trim(), notes, null);
    }

    private List<PaperCard> chosen = List.of();

    private boolean isCommander(Line line) { return chosen.stream().anyMatch(c -> c.getName().equals(line.card.getName())); }

    private static String clean(String problem) {
        String one = problem.replaceAll("\\s*\\n+\\s*", " ").trim();
        return one.endsWith(".") ? one : one + ".";
    }

    private Result fail(String problem) { return new Result(null, null, notes, problem); }

    // ---- Reading ----

    private void parse(String text) {
        String[] lines = text.replace('\u00a0', ' ').replace("\ufeff", "").split("\\R");
        boolean counted = java.util.Arrays.stream(lines).anyMatch(l -> COUNTED.matcher(l.trim()).matches());
        String section = "main";
        int block = 0;
        boolean gap = false;
        int skipped = 0, ignored = 0;
        for (String raw : lines) {
            String line = raw.trim();
            if (line.isEmpty()) {
                gap = true;
                continue;
            }
            Matcher header = HEADER.matcher(line);
            if (header.matches()) {
                String h = header.group(1).toLowerCase();
                section = h.startsWith("command") ? "command" : h.startsWith("side") || h.equals("companion") ? "side"
                        : h.equals("deck") || h.startsWith("main") ? "main" : h.equals("about") ? "about" : "skip";
                gap = false;
                block++;
                continue;
            }
            if (section.equals("about")) {
                if (line.toLowerCase().startsWith("name ")) title = line.substring(5).trim();
                continue;
            }
            // An unmarked commander block ends at the next empty line; so does Arena's.
            if (gap) {
                block++;
                if (section.equals("command")) section = "main";
            }
            gap = false;
            if (counted && !COUNTED.matcher(line).matches()) {
                if (++ignored <= 3 && !line.startsWith("//") && !line.startsWith("#")) notes.add("ignored the line \"" + (line.length() > 40 ? line.substring(0, 40) + "..." : line) + "\"");
                continue;
            }

            String into = section;
            String upper = line.toUpperCase();
            if (MARKED.matcher(line).find() || upper.contains("#!COMMANDER") || upper.startsWith("CM:")) into = "command";
            else if (upper.startsWith("SB:")) into = "side";
            line = MARKED.matcher(line).replaceAll("").replaceFirst("(?i)^(SB|MB|CM)\\s*:\\s*", "").replaceAll("\\s\\^[^^]*\\^", "").replaceFirst("\\s#.*$", "").trim();
            Matcher category = CATEGORY.matcher(line);
            if (category.find()) {
                String c = category.group(1).toLowerCase();
                if (c.contains("commander")) into = "command";
                else if (c.contains("maybeboard") || c.contains("nodeck")) into = "skip";
                else if (c.contains("sideboard")) into = "side";
                line = line.substring(0, category.start()).trim();
            }
            if (into.equals("skip")) {
                skipped++;
                continue;
            }
            Matcher number = Pattern.compile("^(\\d{1,2})x?\\s+(.*)$", Pattern.CASE_INSENSITIVE).matcher(line);
            int count = 1;
            String card = line;
            if (number.matches()) {
                count = Integer.parseInt(number.group(1));
                card = number.group(2).trim();
            }
            PaperCard found = card(count, card);
            if (found == null) unknown.add(card.replaceFirst("\\s*\\([^)]*\\)[^()]*$", ""));
            else if (count > 0) (into.equals("command") ? command : into.equals("side") ? side : main).add(new Line(found, count, block));
        }
        if (skipped > 0) notes.add(skipped + " maybeboard or token line" + (skipped == 1 ? " was" : "s were") + " left out");
    }

    /** The card in the printing asked for if Forge has it, otherwise the same card in another printing. */
    private PaperCard card(int count, String text) {
        String bare = text.replaceAll("\\s*\\*[A-Za-z]\\*", "").trim();
        String name = bare.replaceFirst("\\s*[(\\[][A-Za-z0-9_]{2,7}[)\\]](\\s+\\S+)?\\s*$", "").trim();
        PaperCard any = named(name);
        if (any == null) any = named(bare);
        DeckRecognizer.Token token = reader.recognizeLine(count + " " + bare, DeckSection.Main);
        PaperCard exact = token != null && token.getCard() != null
                && (token.getType() == TokenType.LEGAL_CARD || token.getType() == TokenType.LIMITED_CARD) ? token.getCard() : null;
        // Never let a loose match turn one card into another.
        if (exact != null && (any == null || exact.getName().equals(any.getName()))) return exact;
        return any;
    }

    private static PaperCard named(String name) {
        var db = FModel.getMagicDb().getCommonCards();
        String clean = name.replace('\u2019', '\'').replaceAll("\\s*/{1,3}\\s*", " // ").trim();
        if (clean.isEmpty()) return null;
        PaperCard card = db.getCard(clean);
        if (card == null && clean.contains(" // ")) card = db.getCard(clean.substring(0, clean.indexOf(" // ")));
        if (card == null) card = db.getCard(name.replace('\u2019', '\'').trim());
        return card;
    }

    // ---- Finding the commander ----

    private PaperCard find(String name) {
        String wanted = name.toLowerCase().trim();
        List<Line> all = new ArrayList<>(command);
        all.addAll(main);
        all.addAll(side);
        for (Line l : all) if (l.card.getName().equalsIgnoreCase(wanted)) return l.card;
        for (Line l : all) if (legal(l.card) && l.card.getName().toLowerCase().contains(wanted)) return l.card;
        PaperCard outside = named(name);
        return outside != null && legal(outside) ? outside : null;
    }

    private List<List<PaperCard>> guesses() {
        List<List<PaperCard>> out = new ArrayList<>();
        add(out, side);
        int last = main.get(main.size() - 1).block;
        if (last != main.get(0).block) {
            add(out, main.stream().filter(l -> l.block == last).toList());
            add(out, main.stream().filter(l -> l.block == main.get(0).block).toList());
        }
        if (main.size() > 1) add(out, main.subList(0, 2));
        add(out, main.subList(0, 1));
        return out;
    }

    private void add(List<List<PaperCard>> out, List<Line> lines) {
        if (lines.isEmpty() || lines.size() > 2 || !lines.stream().allMatch(l -> l.count == 1 && legal(l.card))) return;
        out.add(lines.stream().map(Line::card).toList());
    }

    private List<PaperCard> legends() {
        return new ArrayList<>(new LinkedHashSet<>(main.stream().filter(l -> l.count == 1).map(Line::card).filter(Lists::legal).toList()));
    }

    private static boolean legal(PaperCard card) { return GameType.Commander.getDeckFormat().isLegalCommander(card.getRules()); }

    private static int total(List<Line> lines) { return lines.stream().mapToInt(Line::count).sum(); }

    static String problem(Deck deck) { return GameType.Commander.getDeckFormat().getDeckConformanceProblem(deck); }

    private Deck build(List<PaperCard> commanders) {
        chosen = commanders;
        Deck deck = new Deck("deck");
        commanders.forEach(c -> deck.getOrCreate(DeckSection.Commander).add(c));
        List<String> left = new ArrayList<>(commanders.stream().map(PaperCard::getName).toList());
        List<Line> all = new ArrayList<>(main);
        // A marked commander that was not the one chosen is still a card of the deck.
        all.addAll(command);
        for (Line l : all) {
            int count = l.count;
            if (left.remove(l.card.getName())) count--;
            if (count > 0) deck.getMain().add(l.card, count);
        }
        return deck;
    }
}
