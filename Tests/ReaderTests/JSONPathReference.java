import com.jayway.jsonpath.JsonPath;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.*;
import net.minidev.json.JSONValue;

/** Development oracle only. Uses fresh documents and the pinned original parser. */
public final class JSONPathReference {
    public static void main(String[] args) throws Exception {
        List<?> cases = (List<?>) JSONValue.parseWithException(Files.readString(Path.of(args[0])));
        List<Map<String, Object>> results = new ArrayList<>();
        for (Object input : cases) {
            Map<?, ?> test = (Map<?, ?>) input;
            Map<String, Object> result = new LinkedHashMap<>();
            result.put("id", test.get("id"));
            result.put("path", test.get("path"));
            String document = test.containsKey("documentJSON") ? (String)test.get("documentJSON") : JSONValue.toJSONString(test.get("document"));
            result.put("documentJSON", document);
            try {
                JsonPath path = JsonPath.compile((String) test.get("path"));
                Object value = path.read(document);
                result.put("values", path.isDefinite() ? Collections.singletonList(value) : value);
                // The original AnalyzeByJSonPath joins only its outer List. Nested
                // JSON-smart objects and KeySet views retain their own toString().
                List<String> strings = new ArrayList<>();
                if (value instanceof List<?> list) {
                    for (Object item : list) strings.add(String.valueOf(item));
                } else strings.add(String.valueOf(value));
                result.put("strings", strings);
                result.put("string", String.join("\n", strings));
                result.put("elements", value instanceof List<?> ? value : Collections.emptyList());
            } catch (Exception error) {
                result.put("error", error.getClass().getSimpleName());
            }
            results.add(result);
        }
        Files.writeString(Path.of(args[1]), JSONValue.toJSONString(results) + "\n");
        System.out.println("PASS original JSONPath 2.10.0 executed " + results.size() + " cases");
    }
}
