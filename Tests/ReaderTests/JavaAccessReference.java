import com.script.rhino.RhinoClassShutter;
import com.script.rhino.RhinoWrapFactory;
import org.mozilla.javascript.*;
import java.nio.file.*;
import java.nio.charset.StandardCharsets;

/** JDK objects with the fixed reader's actual wrappers; Android bindings are metadata only. */
public final class JavaAccessReference {
    public static void main(String[] args) throws Exception {
        ContextFactory.initGlobal(new ContextFactory() {
            protected Context makeContext() {
                Context cx=super.makeContext();
                cx.setLanguageVersion(Context.VERSION_ES6);
                cx.setInterpretedMode(true);
                cx.setClassShutter(RhinoClassShutter.INSTANCE);
                cx.setWrapFactory(RhinoWrapFactory.INSTANCE);
                cx.setMaximumInterpreterStackDepth(1000);
                return cx;
            }
            protected boolean hasFeature(Context cx,int feature) {
                return feature==Context.FEATURE_ENABLE_JAVA_MAP_ACCESS || super.hasFeature(cx,feature);
            }
        });
        Context cx=Context.enter();
        try {
            Scriptable dataScope=cx.initStandardObjects();
            NativeArray rows=(NativeArray)NativeJSON.parse(cx,dataScope,Files.readString(Path.of(args[0]),StandardCharsets.UTF_8),(c,s,t,a)->a[1]);
            NativeArray output=(NativeArray)cx.newArray(dataScope,Math.toIntExact(rows.getLength()));
            for(int i=0;i<rows.getLength();i++) {
                Scriptable row=(Scriptable)rows.get(i,rows);
                Scriptable scope=cx.initStandardObjects();
                Object result;
                try {result=cx.evaluateString(scope,Context.toString(row.get("code",row)),"synthetic-access",1,null);}
                catch(RhinoException error) {result="error:"+error.getClass().getSimpleName()+(error instanceof EcmaError?":"+((EcmaError)error).getName():"");}
                output.put(i,output,result==Undefined.instance?"undefined":result);
            }
            Files.writeString(Path.of(args[1]),Context.toString(NativeJSON.stringify(cx,dataScope,output,null,null)),StandardCharsets.UTF_8);
        } finally {Context.exit();}
    }
}
