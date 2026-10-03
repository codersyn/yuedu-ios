import com.google.gson.*;
import java.nio.file.*;
public class SourceRateScalarReference {
 static class Field {String concurrentRate;}
 public static void main(String[] args)throws Exception {
  Gson gson=new GsonBuilder().registerTypeAdapter(String.class,new io.legado.app.utils.StringJsonDeserializer()).setObjectToNumberStrategy(ToNumberPolicy.LONG_OR_DOUBLE).disableHtmlEscaping().setPrettyPrinting().create();
  JsonArray inputs=JsonParser.parseString(Files.readString(Path.of(args[0]))).getAsJsonArray(),result=new JsonArray();
  for(JsonElement fixture:inputs) {
   String raw=fixture.getAsJsonObject().get("raw").getAsString();
   result.add(gson.fromJson("{\"concurrentRate\":"+raw+"}",Field.class).concurrentRate);
  }
  Files.writeString(Path.of(args[1]),new Gson().toJson(result));
 }
}
