import com.script.ScriptBindings;
import org.mozilla.javascript.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.io.StringReader;

/** Synthetic fixtures only: original bindings, standard-scope method and sealing. */
public final class SharedScopeReference {
    static String error(RhinoException ex) {
        return "error:" + ex.getClass().getSimpleName()
            + (ex instanceof EcmaError ? ":" + ((EcmaError) ex).getName() : "");
    }
    public static void main(String[] args) throws Exception {
        ContextFactory.initGlobal(new ContextFactory() {
            protected Context makeContext() {
                Context cx = super.makeContext();
                cx.setLanguageVersion(Context.VERSION_ES6);
                cx.setInterpretedMode(true);
                return cx;
            }
            protected boolean hasFeature(Context cx, int feature) {
                return feature == Context.FEATURE_ENABLE_JAVA_MAP_ACCESS || super.hasFeature(cx, feature);
            }
        });
        Context cx = Context.enter();
        try {
            Scriptable dataScope = cx.initStandardObjects();
            NativeArray fixtures = (NativeArray) NativeJSON.parse(cx, dataScope,
                Files.readString(Path.of(args[0]), StandardCharsets.UTF_8), (c, s, t, a) -> a[1]);
            NativeArray results = (NativeArray) cx.newArray(dataScope, Math.toIntExact(fixtures.getLength()));
            for (int i = 0; i < fixtures.getLength(); i++) {
                Scriptable row = (Scriptable) fixtures.get(i, fixtures);
                ScriptBindings shared = (ScriptBindings) OriginalScopeEngine.INSTANCE.getRuntimeScope(new ScriptBindings());
                NativeArray rules = (NativeArray) row.get("rules", row);
                NativeArray values = (NativeArray) cx.newArray(dataScope, Math.toIntExact(rules.getLength()));
                try {
                    Object library = row.get("library", row);
                    String[] scripts = library instanceof NativeArray
                        ? java.util.Arrays.stream(((NativeArray) library).toArray()).map(Context::toString).toArray(String[]::new)
                        : new String[] {Context.toString(library)};
                    for (String code : scripts)
                        cx.evaluateReader(shared, new StringReader(code), "synthetic-library", 1, null);
                    shared.sealObject();
                } catch (RhinoException ex) {
                    results.put(i, results, "init:" + error(ex));
                    continue;
                }
                for (int j = 0; j < rules.getLength(); j++) {
                    Scriptable rule = (Scriptable) rules.get(j, rules);
                    ScriptBindings bindings = new ScriptBindings();
                    bindings.setPrototype(shared);
                    Object raw = rule.get("bindings", rule);
                    if (raw instanceof Scriptable) {
                        Scriptable fields = (Scriptable) raw;
                        for (Object id : fields.getIds()) {
                            String name = Context.toString(id);
                            bindings.set(name, fields.get(name, fields));
                        }
                    }
                    Object value;
                    try {
                        value = cx.evaluateReader(bindings, new StringReader(Context.toString(rule.get("code", rule))),
                            "synthetic-rule", 1, null);
                        if (value == Undefined.instance) value = "undefined";
                    } catch (RhinoException ex) { value = error(ex); }
                    values.put(j, values, value);
                }
                results.put(i, results, values);
            }
            Object json = NativeJSON.stringify(cx, dataScope, results, null, null);
            Files.writeString(Path.of(args[1]), Context.toString(json), StandardCharsets.UTF_8);
        } finally { Context.exit(); }
    }
}
