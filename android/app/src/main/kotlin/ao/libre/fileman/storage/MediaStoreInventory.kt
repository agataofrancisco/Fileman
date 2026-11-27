package ao.libre.fileman.storage

import android.app.Activity
import android.content.ContentResolver
import android.content.ContentUris
import android.content.Context
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.util.Log
import java.util.ArrayList

/**
 * Inventário de mídia via MediaStore (scoped storage).
 * Consulta imagens, vídeos e áudio indexados, incluindo mídia partilhada
 * de outras aplicações quando as permissões apropriadas forem concedidas.
 *
 * Não acede a diretórios privados de outras apps nem a /Android/data.
 */
class MediaStoreInventory(private val context: Context, private val activity: Activity) {

    private val TAG = "MediaStoreInventory"

    // Colunas mínimas projeção (evitar ler tudo)
    private val FILE_PROJECTION = arrayOf(
        MediaStore.Files.FileColumns._ID,
        MediaStore.Files.FileColumns.DISPLAY_NAME,
        MediaStore.Files.FileColumns.SIZE,
        MediaStore.Files.FileColumns.MIME_TYPE,
        MediaStore.Files.FileColumns.DATE_MODIFIED,
        MediaStore.Files.FileColumns.DATE_TAKEN,
        MediaStore.Files.FileColumns.DATE_ADDED,
        MediaStore.Files.FileColumns.BUCKET_DISPLAY_NAME,
        MediaStore.Files.FileColumns.DATA,
        MediaStore.Files.FileColumns.IS_TRASHED,
        MediaStore.Images.ImageColumns.WIDTH,
        MediaStore.Images.ImageColumns.HEIGHT,
        MediaStore.Video.VideoColumns.DURATION
    )

    data class MediaItem(
        val id: String,
        val displayName: String,
        val sizeBytes: Long,
        val mimeType: String?,
        val modifiedAt: Long?,
        val capturedAt: Long?,
        val addedAt: Long?,
        val bucket: String?,
        val uri: String,
        val isTrashed: Boolean,
        val width: Int?,
        val height: Int?,
        val durationMs: Long?,
        val mediaKind: String,
        val sourceKind: String,
    )

    /**
     * Consulta itens de mídia do MediaStore.
     * @param mediaType "image", "video", "audio" ou null para todos
     * @param limit máximo de itens (paginação simples)
     * @param whatsappOnly se verdadeiro, filtra apenas caminhos WhatsApp
     */
    fun queryMedia(
        mediaType: String? = null,
        limit: Int = 200,
        whatsappOnly: Boolean = false
    ): List<MediaItem> {
        val resolver = context.contentResolver
        val items = ArrayList<MediaItem>()

        val collectionUri: Uri
        val selectionBuilder = StringBuilder()
        val selectionArgs = ArrayList<String>()

        when (mediaType) {
            "image" -> {
                collectionUri = MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                selectionBuilder.append("${MediaStore.Images.ImageColumns.IS_TRASHED} = 0")
            }
            "video" -> {
                collectionUri = MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                selectionBuilder.append("${MediaStore.Video.VideoColumns.IS_TRASHED} = 0")
            }
            "audio" -> {
                collectionUri = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
                selectionBuilder.append("${MediaStore.Audio.AudioColumns.IS_TRASHED} = 0")
            }
            else -> {
                collectionUri = MediaStore.Files.getContentUri("external")
                selectionBuilder.append("${MediaStore.Files.FileColumns.MEDIA_TYPE} IS NOT NULL")
                selectionBuilder.append(" AND ${MediaStore.Files.FileColumns.IS_TRASHED} = 0")
            }
        }

        if (whatsappOnly) {
            selectionBuilder.append(" AND (")
            selectionBuilder.append("${MediaStore.Files.FileColumns.DATA} LIKE ? ")
            selectionBuilder.append(" OR ")
            selectionBuilder.append("${MediaStore.Files.FileColumns.DISPLAY_NAME} LIKE ? ")
            selectionBuilder.append(")")
            selectionArgs.add("%WhatsApp%")
            selectionArgs.add("%WhatsApp%")
        }

        val sortOrder = "${MediaStore.Files.FileColumns.DATE_MODIFIED} DESC"
        var cursor: Cursor? = null

        try {
            cursor = resolver.query(
                collectionUri,
                FILE_PROJECTION,
                selectionBuilder.toString(),
                selectionArgs.toTypedArray(),
                sortOrder
            )

            if (cursor != null) {
                val idIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns._ID)
                val nameIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns.DISPLAY_NAME)
                val sizeIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns.SIZE)
                val mimeIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns.MIME_TYPE)
                val modIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns.DATE_MODIFIED)
                val takenIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns.DATE_TAKEN)
                val addedIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns.DATE_ADDED)
                val bucketIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns.BUCKET_DISPLAY_NAME)
                val dataIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns.DATA)
                val trashedIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns.IS_TRASHED)
                val widthIdx = cursor.getColumnIndex(MediaStore.Images.ImageColumns.WIDTH)
                val heightIdx = cursor.getColumnIndex(MediaStore.Images.ImageColumns.HEIGHT)
                val durationIdx = cursor.getColumnIndex(MediaStore.Video.VideoColumns.DURATION)

                var count = 0
                while (cursor.moveToNext() && count < limit) {
                    val id = if (idIdx >= 0) cursor.getString(idIdx) else ""
                    val name = if (nameIdx >= 0) cursor.getString(nameIdx) else ""
                    val size = if (sizeIdx >= 0) cursor.getLong(sizeIdx) else 0L
                    val mime = if (mimeIdx >= 0) cursor.getString(mimeIdx) else null
                    val modified = if (modIdx >= 0) cursor.getLong(modIdx) else null
                    val captured = if (takenIdx >= 0) cursor.getLong(takenIdx) else null
                    val added = if (addedIdx >= 0) cursor.getLong(addedIdx) else null
                    val bucket = if (bucketIdx >= 0) cursor.getString(bucketIdx) else null
                    val dataPath = if (dataIdx >= 0) cursor.getString(dataIdx) else null
                    val trashed = if (trashedIdx >= 0) cursor.getInt(trashedIdx) == 1 else false
                    val width = if (widthIdx >= 0) cursor.getInt(widthIdx) else null
                    val height = if (heightIdx >= 0) cursor.getInt(heightIdx) else null
                    val duration = if (durationIdx >= 0) cursor.getLong(durationIdx) else null

                    val uri = ContentUris.withAppendedId(collectionUri, id.toLongOrNull() ?: 0L).toString()

                    var kind = "document"
                    when {
                        mime?.startsWith("image/") == true -> kind = "image"
                        mime?.startsWith("video/") == true -> kind = "video"
                        mime?.startsWith("audio/") == true -> kind = "audio"
                    }

                    var sourceKind = "mediastore"
                    if (dataPath?.contains("WhatsApp") == true || name.contains("WhatsApp", ignoreCase = true)) {
                        sourceKind = "whatsapp_media"
                    }

                    items.add(MediaItem(
                        id = id,
                        displayName = name,
                        sizeBytes = size,
                        mimeType = mime,
                        modifiedAt = modified,
                        capturedAt = captured,
                        addedAt = added,
                        bucket = bucket,
                        uri = uri,
                        isTrashed = trashed,
                        width = width,
                        height = height,
                        durationMs = duration,
                        mediaKind = kind,
                        sourceKind = sourceKind
                    ))
                    count++
                }
            }
        } catch (e: Exception) {
            Log.e(TAG, "Erro ao consultar MediaStore", e)
        } finally {
            cursor?.close()
        }

        return items
    }

    fun getContentUriForId(mediaType: String, id: String): Uri {
        return when (mediaType) {
            "image" -> MediaStore.Images.Media.EXTERNAL_CONTENT_URI
            "video" -> MediaStore.Video.Media.EXTERNAL_CONTENT_URI
            "audio" -> MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
            else -> MediaStore.Files.getContentUri("external")
        }.buildUpon().appendPath(id).build()
    }
}
