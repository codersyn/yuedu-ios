import com.google.gson.*
import java.io.File

fun main(args: Array<String>) {
    val input = JsonParser.parseString(File(args[0]).readText()).asJsonArray
    val output = JsonArray()
    for (item in input) {
        val row = item.asJsonObject
        val value = row.get("input").asString
        output.add(if (row.get("kind").asString == "name") BookMetadataOriginal.formatBookName(value)
            else BookMetadataOriginal.formatBookAuthor(value))
    }
    File(args[1]).writeText(GsonBuilder().setPrettyPrinting().create().toJson(output))
}
