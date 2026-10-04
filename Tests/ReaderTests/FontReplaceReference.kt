import com.google.gson.*
import io.legado.app.model.analyzeRule.QueryTTF
import java.io.File
import java.util.Base64

fun main(args: Array<String>) {
    val inputs = JsonParser.parseString(File(args[0]).readText()).asJsonArray
    val fonts = inputs.associate { item ->
        val row = item.asJsonObject
        row.get("id").asString to row.get("font").asString
    }
    val cases = JsonParser.parseString(File(args[1]).readText()).asJsonArray
    val output = JsonArray()
    for (item in cases) {
        val row = item.asJsonObject
        fun font(name: String): QueryTTF? {
            val value = row.get(name)
            if (value.isJsonNull) return null
            return QueryTTF(Base64.getDecoder().decode(fonts[value.asString]))
        }
        val points = row.getAsJsonArray("codepoints").map { it.asInt }.toIntArray()
        val text = String(points, 0, points.size)
        val result = originalReplaceFont(text, font("errorFont"), font("correctFont"), row.get("filter").asBoolean)
        val returned = JsonArray()
        result.codePoints().forEach { returned.add(it) }
        output.add(returned)
    }
    File(args[2]).writeText(GsonBuilder().setPrettyPrinting().create().toJson(output))
}
