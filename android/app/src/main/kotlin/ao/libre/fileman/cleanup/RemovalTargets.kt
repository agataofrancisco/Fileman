package ao.libre.fileman.cleanup

import android.content.ContentUris
import android.content.Context
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import java.io.File

/**
 * Diz como cada ficheiro pode ser removido, antes de o pedir ao Android:
 *  - `media`: aceita Reciclagem; `target` é o URI a usar;
 *  - `file`: só pode ser apagado de vez;
 *  - `missing`: já não existe;
 *  - `unsupported`: esta aplicação não o consegue remover.
 */
class RemovalTargets(private val context: Context) {

    fun resolve(uris: List<String>): List<Map<String, String?>> = uris.map { raw ->
        val uri = Uri.parse(raw)
        val (kind, target) = when {
            uri.scheme == "file" -> resolveFile(uri)
            uri.authority == MediaStore.AUTHORITY -> resolveMedia(uri)
            else -> "unsupported" to null
        }
        mapOf("uri" to raw, "kind" to kind, "target" to target?.toString())
    }

    private fun resolveFile(uri: Uri): Pair<String, Uri?> {
        val file = File(uri.path ?: return "missing" to null)
        if (!file.exists()) return "missing" to null
        val target = mediaUri(
            MediaStore.Files.getContentUri("external"),
            "${MediaStore.MediaColumns.DATA} = ?",
            arrayOf(file.absolutePath)
        )
        return if (target != null) "media" to target else "file" to null
    }

    private fun resolveMedia(uri: Uri): Pair<String, Uri?> {
        // A Reciclagem e a eliminação com confirmação existem desde o Android 11.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return "unsupported" to null
        val id = ContentUris.parseId(uri)
        val exists = context.contentResolver.query(
            uri, arrayOf(MediaStore.MediaColumns._ID), null, null, null
        )?.use { it.moveToFirst() } ?: return "unsupported" to null
        if (!exists) return "missing" to null
        val target = mediaUri(
            MediaStore.Files.getContentUri("external"),
            "${MediaStore.MediaColumns._ID} = ?",
            arrayOf(id.toString())
        )
        return if (target != null) "media" to target else "unsupported" to null
    }

    /** Os pedidos do sistema só aceitam imagens, vídeos e áudio. */
    private fun mediaUri(collection: Uri, selection: String, args: Array<String>): Uri? {
        val columns = arrayOf(
            MediaStore.MediaColumns._ID,
            MediaStore.Files.FileColumns.MEDIA_TYPE
        )
        return context.contentResolver.query(collection, columns, selection, args, null)
            ?.use { cursor ->
                if (!cursor.moveToFirst()) return null
                val typed = when (cursor.getInt(1)) {
                    MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE ->
                        MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                    MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO ->
                        MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                    MediaStore.Files.FileColumns.MEDIA_TYPE_AUDIO ->
                        MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
                    else -> return null
                }
                ContentUris.withAppendedId(typed, cursor.getLong(0))
            }
    }
}
