package ao.libre.fileman.storage

import android.content.ContentResolver
import android.content.ContentUris
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.util.Log
import android.util.Size
import java.io.ByteArrayOutputStream

/**
 * Carrega miniaturas de itens do MediaStore como JPEG em memória.
 *
 * Flutter não consegue usar Image.network com content:// — por isso as
 * miniaturas são obtidas nativamente e devolvidas como Uint8List.
 */
object ThumbnailLoader {

    private const val TAG = "ThumbnailLoader"

    fun load(resolver: ContentResolver, uri: Uri, size: Int): ByteArray? {
        val target = if (size <= 0) 256 else size
        return try {
            val bitmap = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                resolver.loadThumbnail(uri, Size(target, target), null)
            } else {
                loadLegacy(resolver, uri, target)
            }
            bitmap?.let { toJpeg(it) }
        } catch (e: Exception) {
            Log.w(TAG, "Miniatura indisponível para $uri: ${e.message}")
            null
        }
    }

    private fun loadLegacy(resolver: ContentResolver, uri: Uri, size: Int): Bitmap? {
        val id = try {
            ContentUris.parseId(uri)
        } catch (e: Exception) {
            return null
        }
        val isVideo = uri.toString().contains("video", ignoreCase = true)
        return if (isVideo) {
            @Suppress("DEPRECATION")
            MediaStore.Video.Thumbnails.getThumbnail(
                resolver, id, MediaStore.Video.Thumbnails.MINI_KIND, null
            )
        } else {
            @Suppress("DEPRECATION")
            MediaStore.Images.Thumbnails.getThumbnail(
                resolver, id, MediaStore.Images.Thumbnails.MINI_KIND, null
            )
        }
    }

    private fun toJpeg(bitmap: Bitmap): ByteArray {
        val out = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.JPEG, 82, out)
        return out.toByteArray()
    }
}
