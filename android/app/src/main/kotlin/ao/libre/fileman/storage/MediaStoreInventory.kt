package ao.libre.fileman.storage

import android.app.Activity
import android.content.ContentResolver
import android.content.ContentUris
import android.content.Context
import android.database.Cursor
import android.net.Uri
import android.os.Bundle
import android.os.Build
import android.provider.MediaStore
import android.util.Log
import java.util.ArrayList

/**
 * Inventário de mídia via MediaStore (scoped storage).
 *
 * Consulta imagens, vídeos e áudio indexados, incluindo mídia partilhada de
 * outras aplicações quando as permissões apropriadas forem concedidas.
 *
 * Não acede a diretórios privados de outras apps nem a /Android/data.
 *
 * Notas de compatibilidade:
 *  - RELATIVE_PATH só existe a partir da API 29.
 *  - IS_TRASHED só existe a partir da API 30.
 *  - Colunas de imagem/vídeo/áudio são projetadas por tipo de coleção para
 *    evitar "Invalid column" em coleções que não as suportam.
 *  - DATE_MODIFIED e DATE_ADDED são devolvidos em milissegundos (o
 *    MediaStore armazena-os em segundos); DATE_TAKEN já está em ms.
 */
class MediaStoreInventory(
    private val context: Context,
    @Suppress("UNUSED_PARAMETER") activity: Activity
) {

    private val TAG = "MediaStoreInventory"

    data class MediaItem(
        val id: String,
        val displayName: String,
        val sizeBytes: Long,
        val mimeType: String?,
        val modifiedAt: Long?,
        val capturedAt: Long?,
        val addedAt: Long?,
        val bucket: String?,
        val relativePath: String?,
        val uri: String,
        val isTrashed: Boolean,
        val width: Int?,
        val height: Int?,
        val durationMs: Long?,
        val mediaKind: String,
        val sourceKind: String,
        val volumeName: String?,
    )

    /**
     * Consulta itens de mídia do MediaStore.
     *
     * @param mediaType "image", "video", "audio", "document" ou null (imagem+vídeo+áudio)
     * @param limit máximo global de itens
     * @param whatsappOnly filtra apenas caminhos/nomes de WhatsApp
     * @param relativePath filtra por pasta exata (ex.: "Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Images/")
     * @param minSizeBytes tamanho mínimo em bytes
     * @param modifiedAfterMs modificado depois de (epoch ms)
     * @param sortBySize ordena por tamanho decrescente (em vez de data)
     */
    fun queryMedia(
        mediaType: String? = null,
        limit: Int = 200,
        offset: Int = 0,
        whatsappOnly: Boolean = false,
        relativePath: String? = null,
        minSizeBytes: Long? = null,
        modifiedAfterMs: Long? = null,
        sortBySize: Boolean = false
    ): List<MediaItem> {
        val types: List<String> = when (mediaType) {
            "image", "video", "audio", "document" -> listOf(mediaType)
            else -> listOf("image", "video", "audio")
        }

        val all = ArrayList<MediaItem>()
        for (type in types) {
            all.addAll(
                queryCollection(
                    type = type,
                    limit = limit,
                    offset = offset.coerceAtLeast(0),
                    whatsappOnly = whatsappOnly,
                    relativePath = relativePath,
                    minSizeBytes = minSizeBytes,
                    modifiedAfterMs = modifiedAfterMs,
                    sortBySize = sortBySize
                )
            )
        }

        all.sortWith(
            if (sortBySize) {
                compareByDescending { it.sizeBytes }
            } else {
                compareByDescending { it.modifiedAt ?: 0L }
            }
        )

        return if (all.size > limit) ArrayList(all.subList(0, limit)) else all
    }

    private fun queryCollection(
        type: String,
        limit: Int,
        offset: Int,
        whatsappOnly: Boolean,
        relativePath: String?,
        minSizeBytes: Long?,
        modifiedAfterMs: Long?,
        sortBySize: Boolean
    ): List<MediaItem> {
        val resolver = context.contentResolver
        val items = ArrayList<MediaItem>()

        val collectionUri: Uri
        val isFilesCollection: Boolean
        when (type) {
            "image" -> {
                collectionUri = MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                isFilesCollection = false
            }
            "video" -> {
                collectionUri = MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                isFilesCollection = false
            }
            "audio" -> {
                collectionUri = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
                isFilesCollection = false
            }
            else -> {
                collectionUri = MediaStore.Files.getContentUri("external")
                isFilesCollection = true
            }
        }

        val selectionBuilder = StringBuilder()
        val selectionArgs = ArrayList<String>()

        fun and(clause: String) {
            if (selectionBuilder.isNotEmpty()) selectionBuilder.append(" AND ")
            selectionBuilder.append(clause)
        }

        if (isFilesCollection) {
            // Documentos: excluir imagem/vídeo/áudio já cobertos pelas coleções próprias.
            // MEDIA_TYPE pode ser NULL em documentos; NULL NOT IN (...) não os inclui.
            and(
                "(${MediaStore.Files.FileColumns.MEDIA_TYPE} IS NULL OR " +
                    "${MediaStore.Files.FileColumns.MEDIA_TYPE} NOT IN (" +
                    "${MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE}, " +
                    "${MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO}, " +
                    "${MediaStore.Files.FileColumns.MEDIA_TYPE_AUDIO}))"
            )
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            and("${MediaStore.MediaColumns.IS_TRASHED} = 0")
        }

        if (whatsappOnly) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                and(
                    "(${MediaStore.MediaColumns.RELATIVE_PATH} LIKE ? OR " +
                        "${MediaStore.MediaColumns.DISPLAY_NAME} LIKE ?)"
                )
            } else {
                and(
                    "(${MediaStore.MediaColumns.DATA} LIKE ? OR " +
                        "${MediaStore.MediaColumns.DISPLAY_NAME} LIKE ?)"
                )
            }
            selectionArgs.add("%whatsapp%")
            selectionArgs.add("%whatsapp%")
        }

        if (!relativePath.isNullOrBlank()) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                and("${MediaStore.MediaColumns.RELATIVE_PATH} = ?")
                selectionArgs.add(normalizeRelativePath(relativePath))
            } else {
                and("${MediaStore.MediaColumns.DATA} LIKE ?")
                selectionArgs.add("%/${relativePath.trim('/')}/%")
            }
        }

        if (minSizeBytes != null && minSizeBytes > 0) {
            and("${MediaStore.MediaColumns.SIZE} >= ?")
            selectionArgs.add(minSizeBytes.toString())
        }

        if (modifiedAfterMs != null && modifiedAfterMs > 0) {
            and("${MediaStore.MediaColumns.DATE_MODIFIED} >= ?")
            selectionArgs.add((modifiedAfterMs / 1000L).toString())
        }

        val sortOrder = if (sortBySize) {
            "${MediaStore.MediaColumns.SIZE} DESC, ${MediaStore.MediaColumns._ID} DESC"
        } else {
            "${MediaStore.MediaColumns.DATE_MODIFIED} DESC, ${MediaStore.MediaColumns._ID} DESC"
        }

        var cursor: Cursor? = null
        try {
            cursor = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val sortColumns = if (sortBySize) {
                    arrayOf(MediaStore.MediaColumns.SIZE, MediaStore.MediaColumns._ID)
                } else {
                    arrayOf(MediaStore.MediaColumns.DATE_MODIFIED, MediaStore.MediaColumns._ID)
                }
                val queryArgs = Bundle().apply {
                    putString(ContentResolver.QUERY_ARG_SQL_SELECTION, selectionBuilder.toString())
                    putStringArray(
                        ContentResolver.QUERY_ARG_SQL_SELECTION_ARGS,
                        selectionArgs.toTypedArray()
                    )
                    putStringArray(ContentResolver.QUERY_ARG_SORT_COLUMNS, sortColumns)
                    putInt(
                        ContentResolver.QUERY_ARG_SORT_DIRECTION,
                        ContentResolver.QUERY_SORT_DIRECTION_DESCENDING
                    )
                    putInt(ContentResolver.QUERY_ARG_LIMIT, limit)
                    putInt(ContentResolver.QUERY_ARG_OFFSET, offset)
                }
                resolver.query(collectionUri, buildProjection(type), queryArgs, null)
            } else {
                resolver.query(
                    collectionUri,
                    buildProjection(type),
                    selectionBuilder.toString(),
                    selectionArgs.toTypedArray(),
                    sortOrder
                )
            }

            if (cursor != null) {
                val idIdx = cursor.getColumnIndex(MediaStore.MediaColumns._ID)
                val nameIdx = cursor.getColumnIndex(MediaStore.MediaColumns.DISPLAY_NAME)
                val sizeIdx = cursor.getColumnIndex(MediaStore.MediaColumns.SIZE)
                val mimeIdx = cursor.getColumnIndex(MediaStore.MediaColumns.MIME_TYPE)
                val modIdx = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_MODIFIED)
                val addedIdx = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_ADDED)
                val bucketIdx = cursor.getColumnIndex("bucket_display_name")
                val dataIdx = cursor.getColumnIndex(MediaStore.MediaColumns.DATA)
                val relIdx = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    cursor.getColumnIndex(MediaStore.MediaColumns.RELATIVE_PATH)
                } else {
                    -1
                }
                val volumeIdx = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    cursor.getColumnIndex(MediaStore.MediaColumns.VOLUME_NAME)
                } else {
                    -1
                }
                val trashedIdx = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    cursor.getColumnIndex(MediaStore.MediaColumns.IS_TRASHED)
                } else {
                    -1
                }
                val takenIdx = cursor.getColumnIndex("datetaken")
                val widthIdx = cursor.getColumnIndex(MediaStore.MediaColumns.WIDTH)
                val heightIdx = cursor.getColumnIndex(MediaStore.MediaColumns.HEIGHT)
                val durationIdx = cursor.getColumnIndex("duration")

                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O && offset > 0) {
                    cursor.moveToPosition(offset - 1)
                }
                var count = 0
                while (cursor.moveToNext() && count < limit) {
                    val id = if (idIdx >= 0) cursor.getString(idIdx) else ""
                    val name = if (nameIdx >= 0) cursor.getString(nameIdx) ?: "" else ""
                    val size = if (sizeIdx >= 0) cursor.getLong(sizeIdx) else 0L
                    val mime = if (mimeIdx >= 0) cursor.getString(mimeIdx) else null
                    val modifiedSeconds = if (modIdx >= 0) cursor.getLong(modIdx) else null
                    val addedSeconds = if (addedIdx >= 0) cursor.getLong(addedIdx) else null
                    val captured = if (takenIdx >= 0) cursor.getLong(takenIdx) else null
                    val rel = if (relIdx >= 0) cursor.getString(relIdx) else null
                    val dataPath = if (dataIdx >= 0) cursor.getString(dataIdx) else null
                    val rawBucket = if (bucketIdx >= 0) cursor.getString(bucketIdx) else null
                    val trashed = if (trashedIdx >= 0) cursor.getInt(trashedIdx) == 1 else false
                    val width = if (widthIdx >= 0 && !cursor.isNull(widthIdx)) cursor.getInt(widthIdx) else null
                    val height = if (heightIdx >= 0 && !cursor.isNull(heightIdx)) cursor.getInt(heightIdx) else null
                    val duration = if (durationIdx >= 0 && !cursor.isNull(durationIdx)) cursor.getLong(durationIdx) else null

                    val uri = ContentUris.withAppendedId(
                        collectionUri,
                        id.toLongOrNull() ?: 0L
                    ).toString()

                    var kind = "document"
                    when {
                        mime?.startsWith("image/") == true -> kind = "image"
                        mime?.startsWith("video/") == true -> kind = "video"
                        mime?.startsWith("audio/") == true -> kind = "audio"
                    }

                    val isWhatsapp =
                        rel?.contains("whatsapp", ignoreCase = true) == true ||
                            dataPath?.contains("whatsapp", ignoreCase = true) == true ||
                            rawBucket?.contains("whatsapp", ignoreCase = true) == true ||
                            name.contains("WhatsApp", ignoreCase = true)

                    val bucket = rawBucket
                        ?: rel?.trimEnd('/')?.substringAfterLast('/')?.takeIf { it.isNotEmpty() }

                    items.add(
                        MediaItem(
                            id = id,
                            displayName = name,
                            sizeBytes = size,
                            mimeType = mime,
                            modifiedAt = modifiedSeconds?.times(1000L),
                            capturedAt = captured,
                            addedAt = addedSeconds?.times(1000L),
                            bucket = bucket,
                            relativePath = rel,
                            uri = uri,
                            isTrashed = trashed,
                            width = width,
                            height = height,
                            durationMs = duration,
                            mediaKind = kind,
                            sourceKind = if (isWhatsapp) "whatsapp_media" else "mediastore",
                            volumeName = if (volumeIdx >= 0) cursor.getString(volumeIdx) else null
                        )
                    )
                    count++
                }
            }
        } catch (e: Exception) {
            Log.e(TAG, "Erro ao consultar MediaStore ($type)", e)
        } finally {
            cursor?.close()
        }

        return items
    }

    private fun buildProjection(type: String): Array<String> {
        val columns = mutableListOf(
            MediaStore.MediaColumns._ID,
            MediaStore.MediaColumns.DISPLAY_NAME,
            MediaStore.MediaColumns.SIZE,
            MediaStore.MediaColumns.MIME_TYPE,
            MediaStore.MediaColumns.DATE_MODIFIED,
            MediaStore.MediaColumns.DATE_ADDED,
            MediaStore.MediaColumns.DATA
        )

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            columns.add(MediaStore.MediaColumns.RELATIVE_PATH)
            columns.add(MediaStore.MediaColumns.VOLUME_NAME)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            columns.add(MediaStore.MediaColumns.IS_TRASHED)
        }

        when (type) {
            "image" -> {
                columns.add(MediaStore.Images.ImageColumns.BUCKET_DISPLAY_NAME)
                columns.add(MediaStore.Images.ImageColumns.DATE_TAKEN)
                columns.add(MediaStore.MediaColumns.WIDTH)
                columns.add(MediaStore.MediaColumns.HEIGHT)
            }
            "video" -> {
                columns.add(MediaStore.Images.ImageColumns.BUCKET_DISPLAY_NAME)
                columns.add(MediaStore.Images.ImageColumns.DATE_TAKEN)
                columns.add(MediaStore.MediaColumns.WIDTH)
                columns.add(MediaStore.MediaColumns.HEIGHT)
                columns.add(MediaStore.Video.VideoColumns.DURATION)
            }
            "audio" -> {
                columns.add(MediaStore.Audio.AudioColumns.DURATION)
            }
            else -> {
                // Documentos: sem colunas específicas de imagem/vídeo.
            }
        }

        return columns.toTypedArray()
    }

    private fun normalizeRelativePath(path: String): String {
        val trimmed = path.replace('\\', '/').trim('/')
        return if (trimmed.isEmpty()) "/" else "$trimmed/"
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
