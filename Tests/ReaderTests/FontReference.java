import com.google.gson.*;
import io.legado.app.model.analyzeRule.QueryTTF;
import java.nio.file.*;
import java.util.*;
public class FontReference {
    static final Gson gson = new GsonBuilder().serializeNulls().disableHtmlEscaping().setPrettyPrinting().create();
    public static void main(String[] args) throws Exception {
        var cases = JsonParser.parseString(Files.readString(Path.of(args[0]))).getAsJsonArray();
        var output = new JsonArray();
        for (var item: cases) {
            var result = new JsonObject();
            try {
                var font = new QueryTTF(Base64.getDecoder().decode(item.getAsJsonObject().get("font").getAsString()));
                var query = new JsonArray();
                for (var code: item.getAsJsonObject().getAsJsonArray("queries")) {
                    int point = code.getAsInt(); var value = new JsonObject();
                    value.addProperty("point", point); value.addProperty("id", font.getGlyfIdByUnicode(point));
                    value.addProperty("glyf", font.getGlyfByUnicode(point)); value.addProperty("blank", font.isBlankUnicode(point));
                    value.addProperty("reverse", font.getUnicodeByGlyf(font.getGlyfByUnicode(point))); query.add(value);
                }
                var mapped = new JsonArray();
                for (int key:new TreeSet<>(font.unicodeToGlyphId.keySet())) {
                    var entry=new JsonArray();entry.add(key);entry.add(font.unicodeToGlyphId.get(key));mapped.add(entry);
                }
                var glyphs = new JsonArray();
                for (int i = 0; i < 3; i++) glyphs.add(font.getGlyfById(i));
                result.add("queries", query);result.add("mapping",mapped);result.add("glyphs",glyphs);
            } catch (Throwable error) { result.addProperty("error", error.getClass().getName()); }
            output.add(result);
        }
        Files.writeString(Path.of(args[1]),gson.toJson(output));
        var floats = new JsonArray();for(int i=0;i<65536;i++)floats.add(Float.toString(((float)i)/16384.0f));
        Files.writeString(Path.of(args[2]),gson.toJson(floats));
        System.out.println("Original QueryTTF: " + output.size()+" synthetic fonts; 65536 F2DOT14 float spellings");
    }
}
