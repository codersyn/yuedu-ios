import com.google.gson.*
import io.legado.app.utils.HtmlFormatter
import java.nio.file.Files
import java.nio.file.Path

fun main(args: Array<String>) {
    val rows = JsonParser.parseString(Files.readString(Path.of(args[0]))).asJsonArray
    val output = JsonArray()
    for (row in rows) {
        val item = row.asJsonObject
        val input = item.get("input").let { if (it.isJsonNull) null else it.asString }
        output.add(HtmlFormatter.formatKeepImg(input))
    }
    Files.writeString(Path.of(args[1]), GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(output))
}
