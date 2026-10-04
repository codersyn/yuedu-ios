import com.google.gson.*;
import java.nio.file.*;
import org.mozilla.javascript.*;

public class ChapterNumberRhinoReference {
    public static void main(String[] args) throws Exception {
        var rows = JsonParser.parseString(Files.readString(Path.of(args[0]))).getAsJsonArray();
        var output = new JsonArray();
        var cx = Context.enter(); cx.setLanguageVersion(Context.VERSION_ES6);
        try {
            for (var item: rows) {
                var scope = cx.initStandardObjects();
                ScriptableObject.putProperty(scope, "java", Context.javaToJS(new ChapterNumberHost(), scope));
                var result = new JsonObject();
                try {
                    var value = cx.evaluateString(scope, item.getAsJsonObject().get("code").getAsString(), "synthetic-chapter", 1, null);
                    ScriptableObject.putProperty(scope, "value", value);
                    var json = Context.toString(cx.evaluateString(scope, "JSON.stringify(value)", "serialize", 1, null));
                    result.addProperty("accepted", true); result.add("value", JsonParser.parseString(json));
                } catch (RhinoException error) { result.addProperty("accepted", false); }
                output.add(result);
            }
        } finally { Context.exit(); }
        Files.writeString(Path.of(args[1]), new GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(output));
        if (args.length > 2) {
            var digits = new StringBuilder();
            for (int i = 0; i < 65536; i++) digits.append(Character.digit((char)i, 10)).append('\n');
            Files.writeString(Path.of(args[2]), digits);
        }
    }
}
