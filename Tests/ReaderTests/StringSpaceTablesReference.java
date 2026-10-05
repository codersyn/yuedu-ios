import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.security.MessageDigest;
import java.util.HexFormat;

/** All Unicode code points through the original AOSP Character method body. */
public final class StringSpaceTablesReference {
    public static void main(String[] args) throws Exception {
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        StringBuilder points = new StringBuilder("[");
        int count = 0;
        for (int i = 0; i < 1114112; i++) {
            boolean value = AndroidWhitespaceCharacter.isWhitespace(i);
            digest.update((byte) (value ? 1 : 0));
            if (value) { if (count++ > 0) points.append(','); points.append(i); }
        }
        points.append(']');
        String result = "{\"points\":" + points + ",\"sha256\":\"" + HexFormat.of().formatHex(digest.digest()) + "\"}";
        Files.writeString(Path.of(args[0]), result, StandardCharsets.UTF_8);
    }
}
