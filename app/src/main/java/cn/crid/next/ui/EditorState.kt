package cn.crid.next.ui

import androidx.compose.runtime.saveable.Saver
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.io.ByteArrayOutputStream
import java.util.zip.GZIPInputStream
import java.util.zip.GZIPOutputStream

/** Only the saved-state boundary needs a serialized copy of the selection or draft. */
internal inline fun <reified T : Any> editorStateSaver() = Saver<T?, Any>(
    save = { value -> value?.let { packEditorState(Json.encodeToString(it)) } },
    restore = { encoded -> decodeEditorState<T>(encoded) },
)

/** Small states retain the old JSON representation. Repeated lessons can otherwise fill the activity's state bundle. */
internal fun packEditorState(json: String): Any {
    if (json.length < 8_192) return json
    val output = ByteArrayOutputStream()
    GZIPOutputStream(output).bufferedWriter(Charsets.UTF_8).use { it.write(json) }
    return output.toByteArray()
}

internal inline fun <reified T : Any> decodeEditorState(value: Any?): T? = runCatching {
    val json = when (value) {
        is String -> value
        is ByteArray -> GZIPInputStream(value.inputStream()).bufferedReader(Charsets.UTF_8).use { it.readText() }
        else -> return null
    }
    Json.decodeFromString<T>(json)
}.getOrNull()
