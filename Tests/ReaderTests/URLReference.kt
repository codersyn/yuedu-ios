import com.google.gson.*
import io.legado.app.utils.JsURL
import java.nio.file.Files
import java.nio.file.Path

fun main(args: Array<String>) {
    val rows = JsonParser.parseString(Files.readString(Path.of(args[0]))).asJsonArray
    val output = JsonArray()
    for (row in rows) {
        val item = row.asJsonObject
        val result = JsonObject()
        try {
            val url = JsURL(item.get("url").asString, item.get("base")?.let { if (it.isJsonNull) null else it.asString })
            result.addProperty("accepted", true)
            val value = JsonObject()
            value.addProperty("host", url.host); value.addProperty("origin", url.origin); value.addProperty("pathname", url.pathname)
            value.add("searchParams", Gson().toJsonTree(url.searchParams))
            result.add("value", value)
        } catch (error: Exception) { result.addProperty("accepted", false) }
        output.add(result)
    }
    Files.writeString(Path.of(args[1]), GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(output))
}
