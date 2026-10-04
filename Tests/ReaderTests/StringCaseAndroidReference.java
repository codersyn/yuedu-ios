import org.mozilla.javascript.*;

/** Test-only AOSP method dispatch. Original String storage remains a JDK binding. */
public final class StringCaseAndroidReference {
    public static final class Factory extends WrapFactory {
        @Override public Scriptable wrapAsJavaObject(Context cx, Scriptable scope, Object value, Class<?> type) {
            if (value instanceof String) return new StringObject(scope, (String) value, type);
            return super.wrapAsJavaObject(cx, scope, value, type);
        }
    }
    private static final class StringObject extends NativeJavaObject {
        private final Scriptable comparison;
        StringObject(Scriptable scope, String value, Class<?> type) {
            super(scope, value, type);
            comparison = new NativeJavaObject(scope, new AndroidStringComparison(value), null);
        }
        @Override public Object get(String name, Scriptable start) {
            if (!name.equals("equalsIgnoreCase") && !name.equals("compareToIgnoreCase") && !name.equals("regionMatches")) return super.get(name, start);
            Function method = (Function) comparison.get(name, comparison);
            return new BaseFunction() {
                @Override public Object call(Context cx, Scriptable scope, Scriptable ignored, Object[] args) {
                    return method.call(cx, scope, comparison, args);
                }
            };
        }
    }
}
