import com.google.gson.*;
import io.legado.app.utils.URLHost;
import java.nio.file.*;
import org.mozilla.javascript.*;

public class URLRhinoReference {
    public static void main(String[] args) throws Exception {
        if (args.length == 3 && args[2].equals("reader-wrapper")) {
            var shutter = (ClassShutter)Class.forName("com.script.rhino.RhinoClassShutter").getField("INSTANCE").get(null);
            var wrapper = (WrapFactory)Class.forName("com.script.rhino.RhinoWrapFactory").getField("INSTANCE").get(null);
            ContextFactory.initGlobal(new ContextFactory() {
                protected Context makeContext() {
                    Context cx = super.makeContext();
                    cx.setInterpretedMode(true); cx.setClassShutter(shutter); cx.setWrapFactory(wrapper);
                    cx.setMaximumInterpreterStackDepth(1000); return cx;
                }
                protected boolean hasFeature(Context cx, int feature) {
                    return feature == Context.FEATURE_ENABLE_JAVA_MAP_ACCESS || super.hasFeature(cx, feature);
                }
            });
        }
        var rows = JsonParser.parseString(Files.readString(Path.of(args[0]))).getAsJsonArray();
        var output = new JsonArray();
        var cx = Context.enter(); cx.setLanguageVersion(Context.VERSION_ES6);
        try {
            for (var item: rows) {
                var scope = cx.initStandardObjects();
                ScriptableObject.putProperty(scope, "java", Context.javaToJS(new URLHost(), scope));
                var result = new JsonObject();
                try {
                    var value = cx.evaluateString(scope, item.getAsJsonObject().get("code").getAsString(), "synthetic-url", 1, null);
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
