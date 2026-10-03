import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;
import org.mozilla.javascript.*;
public final class SourceRateReference {
 public static void main(String[] args) throws Exception {
  Context cx=Context.enter();
  try {
   Scriptable scope=cx.initStandardObjects();
   ScriptableObject.putProperty(scope,"fixtureJSON",Files.readString(Path.of(args[0]),StandardCharsets.UTF_8));
   NativeArray cases=(NativeArray)cx.evaluateString(scope,"JSON.parse(fixtureJSON)","fixtures",1,null);
   Object[] values=new Object[(int)cases.getLength()];
   for(int i=0;i<values.length;i++) {
    Scriptable fixture=(Scriptable)cases.get(i,cases);String id=Context.toString(fixture.get("id",fixture));
    NativeArray actions=(NativeArray)fixture.get("actions",fixture);Object[] outputs=new Object[(int)actions.getLength()];
    for(int j=0;j<outputs.length;j++) {
     Scriptable a=(Scriptable)actions.get(j,actions);Object rate=a.get("rate",a);Object subkey=a.get("key",a);
     String key=id+":"+(subkey==Scriptable.NOT_FOUND?"default":Context.toString(subkey));
     outputs[j]=reference.RateReference.step(key,rate==null?null:Context.toString(rate),Long.parseLong(Context.toString(a.get("time",a))),Context.toString(a.get("action",a)));
    }
    values[i]=cx.newArray(scope,outputs);
   }
   ScriptableObject.putProperty(scope,"outputs",cx.newArray(scope,values));
   String output=Context.toString(cx.evaluateString(scope,"JSON.stringify(outputs)","serialize",1,null));
   Files.writeString(Path.of(args[1]),output,StandardCharsets.UTF_8);
  } finally {Context.exit();}
 }
}
