import com.google.gson.*;
import io.legado.app.utils.HTMLFormatHost;
import java.nio.file.*;
import org.mozilla.javascript.*;

public class HTMLFormatRhinoReference {
    public static void main(String[] args) throws Exception {
        var rows = JsonParser.parseString(Files.readString(Path.of(args[0]))).getAsJsonArray();
        var output = new JsonArray();
        var cx = Context.enter(); cx.setLanguageVersion(Context.VERSION_ES6);
        try {
            for (var item: rows) {
                var scope = cx.initStandardObjects();
                ScriptableObject.putProperty(scope, "java", Context.javaToJS(new HTMLFormatHost(), scope));
                var result = new JsonObject();
                try {
                    var value = cx.evaluateString(scope, item.getAsJsonObject().get("code").getAsString(), "synthetic-html", 1, null);
                    ScriptableObject.putProperty(scope, "value", value);
                    var json = Context.toString(cx.evaluateString(scope, "JSON.stringify(value)", "serialize", 1, null));
                    result.addProperty("accepted", true); result.add("value", JsonParser.parseString(json));
                } catch (RhinoException error) { result.addProperty("accepted", false); }
                output.add(result);
            }
        } finally { Context.exit(); }
        Files.writeString(Path.of(args[1]), new GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(output));
    }
}
