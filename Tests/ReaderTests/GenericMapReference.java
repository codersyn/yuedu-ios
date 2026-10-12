import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import org.mozilla.javascript.*;

/** Same committed inputs with the fixed reader wrappers; never used by the application. */
public final class GenericMapReference {
    public static void main(String[] args) throws Exception {
        ContextFactory.initGlobal(new ContextFactory() {
            protected Context makeContext() {
                Context cx = super.makeContext();
                try {
                    cx.setClassShutter((ClassShutter) Class.forName("com.script.rhino.RhinoClassShutter").getField("INSTANCE").get(null));
                    cx.setWrapFactory((WrapFactory) Class.forName("com.script.rhino.RhinoWrapFactory").getField("INSTANCE").get(null));
                } catch (ReflectiveOperationException error) { throw new IllegalStateException(error); }
                cx.setLanguageVersion(Context.VERSION_ES6);
                cx.setInterpretedMode(true);
                cx.setMaximumInterpreterStackDepth(1000);
                return cx;
            }
            protected boolean hasFeature(Context cx, int feature) {
                return feature == Context.FEATURE_ENABLE_JAVA_MAP_ACCESS || super.hasFeature(cx, feature);
            }
        });
        Context cx = Context.enter();
        try {
            Scriptable reader = cx.initStandardObjects();
            NativeArray fixtures = (NativeArray) NativeJSON.parse(cx, reader,
                Files.readString(Path.of(args[0]), StandardCharsets.UTF_8), (c, s, t, a) -> a[1]);
            NativeArray outputs = (NativeArray) cx.newArray(reader, Math.toIntExact(fixtures.getLength()));
            for (int i = 0; i < fixtures.getLength(); i++) {
                Scriptable fixture = (Scriptable) fixtures.get(i, fixtures);
                String code = Context.toString(fixture.get("code", fixture));
                Scriptable scope = cx.initStandardObjects();
                if (args.length == 3) {
                    Scriptable standard = scope;
                    scope = cx.newObject(standard);
                    scope.setPrototype(standard);
                    scope.setParentScope(null);
                    ScriptableObject.defineProperty(scope, "java", cx.newObject(scope), 0);
                    cx.evaluateString(scope, Files.readString(Path.of(args[2]), StandardCharsets.UTF_8), "synthetic-hutool-host", 1, null);
                }
                String kind=Context.toString(fixture.get("kind",fixture));
                java.util.Map<String,String> map,other;
                if(kind.equals("linked-tree")) {
                    var type=new com.google.gson.reflect.TypeToken<java.util.Map<String,String>>(){}.getType();
                    map=new com.google.gson.GsonBuilder().registerTypeAdapter(String.class,new io.legado.app.utils.StringJsonDeserializer()).create().fromJson("{\"username\":\"fixture\",\"1\":\"text\",\"nil\":null}",type);
                    other=new com.google.gson.GsonBuilder().registerTypeAdapter(String.class,new io.legado.app.utils.StringJsonDeserializer()).create().fromJson("{\"username\":\"other\"}",type);
                }else {
                    map=kind.equals("hash")?new java.util.HashMap<>():new java.util.LinkedHashMap<>();
                    other=kind.equals("hash")?new java.util.HashMap<>():new java.util.LinkedHashMap<>();
                    map.put("username","fixture");map.put("1","text");map.put("nil",null);other.put("username","other");
                }
                ScriptableObject.putProperty(scope,"m",Context.javaToJS(map,scope));
                ScriptableObject.putProperty(scope,"other",Context.javaToJS(other,scope));
                Scriptable output = cx.newObject(reader);
                try {
                    Object value = cx.evaluateString(scope, code, "synthetic-fixture-" + i, 1, null);
                    ScriptableObject.putProperty(output, "accepted", true);
                    ScriptableObject.putProperty(scope,"__referenceResult",value);
                    ScriptableObject.putProperty(output,"type",cx.evaluateString(scope,"typeof __referenceResult","result-type",1,null));
                    if (value == Undefined.instance) ScriptableObject.putProperty(output, "undefined", true);
                    else ScriptableObject.putProperty(output, "value", value);
                } catch (RhinoException error) {
                    ScriptableObject.putProperty(output, "accepted", false);
                    ScriptableObject.putProperty(output, "exception", error.getClass().getSimpleName());
                    Scriptable wrapped = ScriptRuntime.wrapException(error, scope, cx);
                    ScriptableObject.putProperty(output, "name", Context.toString(wrapped.get("name", wrapped)));
                    if (error instanceof WrappedException) {
                        ScriptableObject.putProperty(output, "cause", ((WrappedException) error).getWrappedException().getClass().getName());
                        // Some reflection messages contain JVM identity hashes. Freeze the
                        // original exception type and script-visible name, not those addresses.
                    }
                }
                outputs.put(i, outputs, output);
            }
            Files.writeString(Path.of(args[1]), Context.toString(NativeJSON.stringify(cx, reader, outputs, null, null)), StandardCharsets.UTF_8);
        } finally { Context.exit(); }
    }
}
