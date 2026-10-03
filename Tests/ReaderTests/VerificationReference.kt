import com.google.gson.*
import java.io.File

fun main(args: Array<String>) {
    val cases = JsonParser.parseString(File(args[0]).readText()).asJsonArray
    val output = JsonArray()
    for (case in cases) {
        val points = case.asJsonObject.getAsJsonArray("codepoints").map { it.asInt }.toIntArray()
        val text = String(points, 0, points.size)
        val result = JsonObject()
        try {
            val actual = originalCode(text)
            result.addProperty("accepted", true)
            val returned = JsonArray()
            actual.codePoints().forEach { returned.add(it) }
            result.add("codepoints", returned)
        } catch (error: NoStackTraceException) {
            result.addProperty("accepted", false)
        }
        output.add(result)
    }
    File(args[1]).writeText(GsonBuilder().setPrettyPrinting().create().toJson(output))
}
