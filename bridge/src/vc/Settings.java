package vc;

import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;

/** What the table remembers between games: decks, levels, speed and sound. */
final class Settings {
    private static final Path FILE = Path.of(System.getProperty("vc.settings", "settings.json"));
    private static JsonObject all;

    static synchronized JsonObject all() {
        if (all == null) {
            try {
                all = JsonParser.parseString(Files.readString(FILE)).getAsJsonObject();
            } catch (IOException | RuntimeException e) {
                all = new JsonObject(); // none yet, or not readable: start with the defaults
            }
        }
        return all.deepCopy();
    }

    /** Forgetting a setting is no reason to stop a game, so a failure is only written to the log. */
    static synchronized void put(String key, JsonElement value) {
        all();
        if (value == null || value.equals(all.get(key))) return;
        all.add(key, value.deepCopy());
        try {
            Path next = FILE.resolveSibling(FILE.getFileName() + ".new");
            Files.writeString(next, Json.GSON.toJson(all));
            Files.move(next, FILE, StandardCopyOption.REPLACE_EXISTING);
        } catch (IOException e) {
            System.err.println("The settings could not be saved: " + e);
        }
    }

    private Settings() {}
}
