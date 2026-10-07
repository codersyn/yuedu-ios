import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import org.mozilla.javascript.*;

/** Fixed AOSP methods/JNI with explicit JDK String storage and target-36 metadata bindings. */
public final class StringRegexAndroidReference {
    public static final class Factory extends WrapFactory {
        @Override public Scriptable wrapAsJavaObject(Context cx, Scriptable scope, Object value, Class<?> type) {
            if (value instanceof String) return new StringObject(scope, (String) value, type);
            return super.wrapAsJavaObject(cx, scope, value, type);
        }
    }
    private static final class StringObject extends NativeJavaObject {
        private final Scriptable methods;
        StringObject(Scriptable scope, String value, Class<?> type) {
            super(scope, value, type);
            methods = new NativeJavaObject(scope, new AndroidStringRegex(value), null);
        }
        @Override public Object get(String name, Scriptable start) {
            if (!name.equals("matches") && !name.equals("replaceAll") && !name.equals("replaceFirst") && !name.equals("split")) return super.get(name, start);
            Function method = (Function) methods.get(name, methods);
            return new BaseFunction() {
                @Override public Object call(Context cx, Scriptable scope, Scriptable ignored, Object[] args) {
                    return method.call(cx, scope, methods, args);
                }
            };
        }
    }
    public static void main(String[] args) throws Exception {
        if (args.length != 2 && !(args.length == 4 && args[2].equals("--android"))) {
            throw new IllegalArgumentException("Usage: fixtures output [--android original-library]");
        }
        boolean android = args.length == 4;
        if (android) System.load(args[3]);
        String input = Files.readString(Path.of(args[0]), StandardCharsets.UTF_8);
        Context cx = Context.enter();
        cx.setLanguageVersion(Context.VERSION_ES6);
        if (android) cx.setWrapFactory(new Factory());
        try {
            Scriptable reader = cx.initStandardObjects();
            ScriptableObject.putProperty(reader, "fixtureJSON", input);
            NativeArray fixtures = (NativeArray) cx.evaluateString(reader, "JSON.parse(fixtureJSON)", "fixtures", 1, null);
            StringBuilder output = new StringBuilder("[");
            for (int i = 0; i < fixtures.getLength(); i++) {
                Scriptable fixture = (Scriptable) fixtures.get(i, fixtures);
                String code = Context.toString(fixture.get("code", fixture));
                String id = Context.toString(fixture.get("id", fixture));
                Scriptable scope = cx.initStandardObjects();
                String prefix = android ? "dev.yuedu.reference.regex" : "java.util.regex";
                cx.evaluateString(scope, "var Pattern=Packages." + prefix + ".Pattern;var Matcher=Packages." + prefix + ".Matcher;", "class-bindings", 1, null);
                Object result;
                try { result = cx.evaluateString(scope, code, id, 1, null); }
                catch (RhinoException ex) { throw new IllegalStateException("Unexpected reference error: " + id, ex); }
                ScriptableObject.putProperty(scope, "fixtureResult", result);
                String value = Context.toString(cx.evaluateString(scope, "JSON.stringify(fixtureResult)", "serialize", 1, null));
                if (i != 0) output.append(',');
                output.append(value);
            }
            output.append(']');
            Files.writeString(Path.of(args[1]), output, StandardCharsets.UTF_8);
        } finally { Context.exit(); }
    }
}
