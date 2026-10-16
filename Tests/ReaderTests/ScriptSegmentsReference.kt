import com.google.gson.*
import io.legado.app.constant.AppPattern
import java.io.File

fun main(args: Array<String>) {
    val cases = JsonParser.parseString(File(args[0]).readText()).asJsonArray
    val output = JsonArray()
    for (case in cases) {
        val input = case.asJsonObject.get("input").asString
        val matcher = AppPattern.JS_PATTERN.matcher(input)
        val matches = JsonArray()
        var start = 0
        while (matcher.find()) {
            val item = JsonObject()
            item.addProperty("prefix", input.substring(start, matcher.start()))
            item.addProperty("code", matcher.group(2) ?: matcher.group(1))
            item.addProperty("suffix", input.substring(matcher.end()))
            item.addProperty("inline", matcher.group(2) != null)
            matches.add(item)
            start = matcher.end()
        }
        output.add(matches)
    }
    File(args[1]).writeText(GsonBuilder().setPrettyPrinting().create().toJson(output))
}
