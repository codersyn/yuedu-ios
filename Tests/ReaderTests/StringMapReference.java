import java.nio.file.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import com.google.gson.*;
import com.google.gson.reflect.TypeToken;
public class StringMapReference {
 public static void main(String[] a) throws Exception {
  Gson gson=new GsonBuilder().registerTypeAdapter(String.class,new io.legado.app.utils.StringJsonDeserializer()).setObjectToNumberStrategy(ToNumberPolicy.LONG_OR_DOUBLE).disableHtmlEscaping().setPrettyPrinting().create(); var type=new TypeToken<Map<String,String>>(){}.getType();
  JsonArray rows=JsonParser.parseString(Files.readString(Path.of(a[0]),StandardCharsets.UTF_8)).getAsJsonArray();
  JsonArray out=new JsonArray();
  for(var row:rows){ JsonObject r=new JsonObject();r.add("id",row.getAsJsonObject().get("id"));
   try {Map<String,String> m=gson.fromJson(row.getAsJsonObject().get("text").getAsString(),type);
    r.addProperty("accepted",true);JsonArray pairs=new JsonArray();if(m!=null)for(var e:m.entrySet()){var p=new JsonArray();p.add(e.getKey());p.add(e.getValue());pairs.add(p);}r.add("pairs",m==null?JsonNull.INSTANCE:pairs);
   }catch(RuntimeException e){r.addProperty("accepted",false);r.addProperty("exception",e.getClass().getSimpleName());}
   out.add(r);
  }String json=gson.toJson(out);StringBuilder escaped=new StringBuilder();for(int i=0;i<json.length();i++){char ch=json.charAt(i);if(ch<128)escaped.append(ch);else escaped.append(String.format("\\u%04x",(int)ch));}Files.writeString(Path.of(a[1]),escaped,StandardCharsets.UTF_8);
 }
}
