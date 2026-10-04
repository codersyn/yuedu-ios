import com.ibm.icu.lang.UCharacter;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;

/** Exhaustive BMP values from the same fixed ICU version as the selected AOSP. */
public final class StringCaseTablesReference {
    public static void main(String[] args) throws Exception {
        String version = UCharacter.getUnicodeVersion().toString();
        if (!version.equals("16.0.0.0")) throw new IllegalStateException("Unexpected ICU Unicode version: " + version);
        StringBuilder result = new StringBuilder("{\"unicodeVersion\":\"" + version + "\",\"upper\":[");
        for (int i = 0; i < 65536; i++) { if (i != 0) result.append(','); result.append(UCharacter.toUpperCase(i)); }
        result.append("],\"lower\":[");
        for (int i = 0; i < 65536; i++) { if (i != 0) result.append(','); result.append(UCharacter.toLowerCase(i)); }
        result.append("]}");
        Files.writeString(Path.of(args[0]), result, StandardCharsets.UTF_8);
    }
}
