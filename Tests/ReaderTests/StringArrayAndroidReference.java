import org.mozilla.javascript.*;

/** AOSP public copy methods with JDK storage/native getCharsNoCheck bindings. */
public final class StringArrayAndroidReference {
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
            methods = new NativeJavaObject(scope, new AndroidStringArray(value), null);
        }
        @Override public Object get(String name, Scriptable start) {
            if (!name.equals("getChars") && !name.equals("getBytes")) return super.get(name, start);
            Function method = (Function) methods.get(name, methods);
            return new BaseFunction() {
                @Override public Object call(Context cx, Scriptable scope, Scriptable ignored, Object[] args) {
                    return method.call(cx, scope, methods, args);
                }
            };
        }
    }
}
