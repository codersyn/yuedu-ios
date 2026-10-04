import com.google.gson.*
import java.nio.file.Files
import java.nio.file.Path

fun main(args: Array<String>) {
    val rows = JsonParser.parseString(Files.readString(Path.of(args[0]))).asJsonArray
    val output = JsonArray()
    val host = ChapterNumberHost()
    for (row in rows) {
        val item = row.asJsonObject
        val input = item.get("input").let { if (it.isJsonNull) null else it.asString }
        val value: Any? = when (item.get("kind").asString) {
            "chapter" -> host.toNumChapter(input)
            "number" -> StringUtils.stringToInt(input)
            "half" -> StringUtils.fullToHalf(input!!)
            else -> error("Unexpected reference case")
        }
        output.add(Gson().toJsonTree(value))
    }
    Files.writeString(Path.of(args[1]), GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(output))
}
