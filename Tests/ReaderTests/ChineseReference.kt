import com.google.gson.*
import io.legado.app.utils.ChineseUtils
import java.nio.file.Files
import java.nio.file.Path
import java.security.MessageDigest

fun main(args: Array<String>) {
    val rows = JsonParser.parseString(Files.readString(Path.of(args[0]))).asJsonArray
    val output = JsonArray()
    for (row in rows) {
        val item = row.asJsonObject
        val text = item.get("input").asString
        output.add(if (item.get("method").asString == "s2t") ChineseUtils.s2t(text) else ChineseUtils.t2s(text))
    }
    Files.writeString(Path.of(args[1]), GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(output))
    val digests = JsonObject()
    for (method in listOf("s2t", "t2s")) {
        val digest = MessageDigest.getInstance("SHA-256")
        var count = 0
        Files.readAllLines(Path.of(args[2], method + ".txt")).forEach { line ->
            if (!line.isEmpty() && !line.startsWith("#") && line.contains('=')) {
                val key = line.substringBefore('=')
                val result = if (method == "s2t") ChineseUtils.s2t(key) else ChineseUtils.t2s(key)
                digest.update((count.toString() + "\t" + result + "\n").toByteArray(Charsets.UTF_8))
                count++
            }
        }
        val value = JsonObject()
        value.addProperty("count", count)
        value.addProperty("sha256", digest.digest().joinToString("") { "%02x".format(it) })
        digests.add(method, value)
    }
    Files.writeString(Path.of(args[3]), GsonBuilder().setPrettyPrinting().create().toJson(digests))
}
