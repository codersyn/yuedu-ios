import org.mozilla.javascript.*;

/** Original AOSP methods with JDK String storage and doRepeat bindings only. */
public final class StringSpaceAndroidReference {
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
            methods = new NativeJavaObject(scope, new AndroidStringSpace(value), null);
        }
        @Override public Object get(String name, Scriptable start) {
            if (!name.equals("strip") && !name.equals("stripLeading") && !name.equals("stripTrailing") && !name.equals("isBlank") && !name.equals("repeat")) return super.get(name, start);
            Function method = (Function) methods.get(name, methods);
            return new BaseFunction() {
                @Override public Object call(Context cx, Scriptable scope, Scriptable ignored, Object[] args) {
                    return method.call(cx, scope, methods, args);
                }
            };
        }
    }
}
