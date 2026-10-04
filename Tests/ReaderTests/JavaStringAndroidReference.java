import org.mozilla.javascript.*;

/** Test-only dispatch: retain actual String storage and Rhino overload conversion. */
public final class JavaStringAndroidReference {
    public static final class Factory extends WrapFactory {
        @Override public Scriptable wrapAsJavaObject(Context cx, Scriptable scope, Object value, Class<?> type) {
            if (value instanceof String) return new StringObject(scope, (String) value, type);
            return super.wrapAsJavaObject(cx, scope, value, type);
        }
    }

    private static final class StringObject extends NativeJavaObject {
        private final Scriptable replacement;
        StringObject(Scriptable scope, String value, Class<?> type) {
            super(scope, value, type);
            replacement = new NativeJavaObject(scope, new AndroidStringReplace(value), null);
        }
        @Override public Object get(String name, Scriptable start) {
            if (!name.equals("replace")) return super.get(name, start);
            Function method = (Function) replacement.get(name, replacement);
            return new BaseFunction() {
                @Override public Object call(Context cx, Scriptable scope, Scriptable ignored, Object[] args) {
                    return method.call(cx, scope, replacement, args);
                }
            };
        }
    }
}
