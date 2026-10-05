import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import org.mozilla.javascript.*;

/** Execute only committed synthetic fixtures in the original Rhino standard scope. */
public final class JavaTypesReference {
    public static void main(String[] args) throws Exception {
        String input = Files.readString(Path.of(args[0]), StandardCharsets.UTF_8);
        Context cx = Context.enter();
        cx.setLanguageVersion(Context.VERSION_ES6);
        boolean androidString = args.length > 2 && args[2].equals("--android-string");
        if (androidString) cx.setWrapFactory((WrapFactory) Class.forName("JavaStringAndroidReference$Factory").getDeclaredConstructor().newInstance());
        boolean androidCase = args.length > 2 && args[2].equals("--android-case");
        if (androidCase) cx.setWrapFactory((WrapFactory) Class.forName("StringCaseAndroidReference$Factory").getDeclaredConstructor().newInstance());
        boolean androidSpace = args.length > 2 && args[2].equals("--android-space");
        if (androidSpace) cx.setWrapFactory((WrapFactory) Class.forName("StringSpaceAndroidReference$Factory").getDeclaredConstructor().newInstance());
        boolean androidArray = args.length > 2 && args[2].equals("--android-array");
        if (androidArray) cx.setWrapFactory((WrapFactory) Class.forName("StringArrayAndroidReference$Factory").getDeclaredConstructor().newInstance());
        boolean androidSplit = args.length > 2 && args[2].equals("--android-split");
        if (androidSplit) cx.setWrapFactory((WrapFactory) Class.forName("StringSplitAndroidReference$Factory").getDeclaredConstructor().newInstance());
        try {
            Scriptable reader = cx.initStandardObjects();
            ScriptableObject.putProperty(reader, "fixtureJSON", input);
            NativeArray fixtures = (NativeArray) cx.evaluateString(reader, "JSON.parse(fixtureJSON)", "fixtures", 1, null);
            StringBuilder output = new StringBuilder("[");
            for (int i = 0; i < fixtures.getLength(); i++) {
                Scriptable fixture = (Scriptable) fixtures.get(i, fixtures);
                String code = Context.toString(fixture.get("code", fixture));
                Scriptable scope = cx.initStandardObjects();
                if (args.length > 2 && !androidString && !androidCase && !androidSpace && !androidArray && !androidSplit) {
                    Scriptable standard = scope;
                    scope = cx.newObject(standard);
                    scope.setPrototype(standard);
                    scope.setParentScope(null);
                    ScriptableObject.defineProperty(scope, "java", cx.newObject(scope), 0);
                    cx.evaluateString(scope, Files.readString(Path.of(args[2]), StandardCharsets.UTF_8), "synthetic-hutool-host", 1, null);
                }
                Object result;
                try {
                    result = cx.evaluateString(scope, code, "synthetic-fixture-" + i, 1, null);
                } catch (RhinoException ex) {
                    throw new IllegalStateException("Unexpected reference error in fixture " + i, ex);
                }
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
