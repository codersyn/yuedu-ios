import com.google.gson.*;
import java.nio.file.*;

/** Pinned development parser only; never used by the application. */
public final class RuleJSONReference {
    public static void main(String[] args) throws Exception {
        Gson gson = new GsonBuilder().setStrictness(Strictness.LENIENT).create();
        JsonArray output = new JsonArray();
        for (JsonElement item : JsonParser.parseString(Files.readString(Path.of(args[0]))).getAsJsonArray()) {
            String input = item.getAsJsonObject().get("input").getAsString();
            JsonObject result = new JsonObject();
            result.addProperty("input", input);
            try { result.addProperty("normalized", gson.fromJson(input, JsonElement.class).toString()); }
            catch (Exception error) { result.addProperty("error", error.getClass().getSimpleName()); }
            output.add(result);
        }
        Files.writeString(Path.of(args[1]), output.toString());
    }
}
