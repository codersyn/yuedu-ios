import java.nio.file.*;
import java.util.*;
import java.util.regex.*;
import net.minidev.json.JSONValue;

/** Actual JDK regex operations in the pinned AnalyzeRule replacement order. */
public final class RegexRuleReference {
    static String replace(String text, String pattern, String replacement, boolean first) {
        if (pattern.isEmpty()) return text;
        Pattern regex;
        try { regex = Pattern.compile(pattern); }
        catch (PatternSyntaxException error) { regex = null; }
        if (first) {
            if (regex != null) {
                try {
                    Matcher match = regex.matcher(text);
                    return match.find() ? regex.matcher(match.group(0)).replaceFirst(replacement) : "";
                } catch (RuntimeException error) { }
            }
            return replacement;
        }
        if (regex != null) {
            try { return regex.matcher(text).replaceAll(replacement); }
            catch (RuntimeException error) { }
        }
        return text.replace(pattern, replacement);
    }
    public static void main(String[] args) throws Exception {
        List<?> cases = (List<?>) JSONValue.parse(Files.readString(Path.of(args[0])));
        List<String> output = new ArrayList<>();
        for (Object value : cases) {
            Map<?,?> item = (Map<?,?>) value;
            output.add(replace((String)item.get("text"), (String)item.get("pattern"),
                    (String)item.get("replacement"), (Boolean)item.get("first")));
        }
        Files.writeString(Path.of(args[1]), JSONValue.toJSONString(output));
    }
}
