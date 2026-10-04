import com.google.gson.*;
import io.legado.app.model.analyzeRule.QueryTTF;
import java.nio.file.*;
import java.util.Base64;
import org.mozilla.javascript.*;

public class FontRhinoReference {
    public static void main(String[] args) throws Exception {
        var fonts = JsonParser.parseString(Files.readString(Path.of(args[0]))).getAsJsonArray();
        var data = Base64.getDecoder().decode(fonts.get(0).getAsJsonObject().get("font").getAsString());
        var rows = JsonParser.parseString(Files.readString(Path.of(args[1]))).getAsJsonArray();
        var output = new JsonArray();
        var cx = Context.enter(); cx.setLanguageVersion(Context.VERSION_ES6);
        try {
            for (var item: rows) {
                var scope = cx.initStandardObjects();
                ScriptableObject.putProperty(scope, "font", Context.javaToJS(new QueryTTF(data), scope));
                var result = new JsonObject();
                try {
                    var value = cx.evaluateString(scope, item.getAsJsonObject().get("code").getAsString(), "synthetic-font", 1, null);
                    ScriptableObject.putProperty(scope, "value", value);
                    var json = Context.toString(cx.evaluateString(scope, "JSON.stringify(value)", "serialize", 1, null));
                    result.addProperty("accepted", true); result.add("value", JsonParser.parseString(json));
                } catch (RhinoException error) { result.addProperty("accepted", false); }
                output.add(result);
            }
        } finally { Context.exit(); }
        Files.writeString(Path.of(args[2]), new GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(output));
    }
}
