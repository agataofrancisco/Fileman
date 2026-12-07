package ao.libre.fileman.storage

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.DocumentsContract
import android.util.Log
import java.util.ArrayList

/**
 * Acesso a pastas via Storage Access Framework (SAF).
 *
 * O utilizador seleciona explicitamente a pasta (ex.: WhatsApp Media) através do
 * picker do sistema. A app recebe uma URI persistente e pode listar conteúdos
 * sem precisar de MANAGE_EXTERNAL_STORAGE nem aceder a /Android/data diretamente.
 *
 * A listagem é hierárquica: o Flutter pode entrar em subpastas usando a URI do
 * documento de cada pasta (parentDocumentUri).
 *
 * Não presumimos que o picker autorize raízes ou /Android/data; apenas a pasta
 * que o utilizador escolher.
 */
class SafDocumentTreeInventory(private val activity: Activity, private val context: Context) {

    private val TAG = "SafDocumentTreeInventory"

    companion object {
        /** Código de request para o picker de árvore de documentos. */
        const val REQUEST_OPEN_TREE = 2001
    }

    /**
     * Abre o picker do sistema para o utilizador escolher uma pasta de documentos.
     * A Activity host deve tratar onActivityResult com REQUEST_OPEN_TREE.
     *
     * @param initialUri sugestão de pasta inicial (API 26+). O picker pode ignorar.
     */
    fun openDocumentTreePicker(initialUri: Uri? = null) {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addCategory(Intent.CATEGORY_DEFAULT)
            if (initialUri != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                putExtra(DocumentsContract.EXTRA_INITIAL_URI, initialUri)
            }
        }
        activity.startActivityForResult(intent, REQUEST_OPEN_TREE)
    }

    /**
     * Processa o resultado do picker de árvore.
     * Retorna a URI da árvore selecionada (ou null se cancelado).
     */
    fun onTreeResult(resultCode: Int, data: Intent?): Uri? {
        if (resultCode == Activity.RESULT_OK && data != null) {
            val treeUri = data.data
            if (treeUri != null) {
                val takeFlags = data.flags and (
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                    )
                if (takeFlags != 0) {
                    try {
                        context.contentResolver.takePersistableUriPermission(treeUri, takeFlags)
                    } catch (e: SecurityException) {
                        Log.w(TAG, "Não foi possível persistir permissão SAF: ${e.message}")
                    }
                }
                Log.i(TAG, "Árvore SAF selecionada: $treeUri")
                return treeUri
            }
        }
        return null
    }

    /** Lista os filhos diretos da raiz da árvore. */
    fun listTreeDocuments(treeUri: Uri, limit: Int = 200): List<SafItem> {
        return listChildren(treeUri, null, limit)
    }

    /**
     * Lista os filhos diretos de um documento (pasta) dentro da árvore.
     *
     * @param parentDocumentUri URI do documento da pasta; null para a raiz da árvore.
     */
    fun listChildren(
        treeUri: Uri,
        parentDocumentUri: Uri? = null,
        limit: Int = 200,
        offset: Int = 0
    ): List<SafItem> {
        val resolver = context.contentResolver
        val items = ArrayList<SafItem>()

        val parentDocId = try {
            if (parentDocumentUri != null) {
                DocumentsContract.getDocumentId(parentDocumentUri)
            } else {
                DocumentsContract.getDocumentId(treeUri)
            }
        } catch (e: Exception) {
            Log.e(TAG, "DocumentId inválido para $parentDocumentUri", e)
            return items
        }

        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED
        )

        val childUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentDocId)

        var cursor: android.database.Cursor? = null
        try {
            cursor = resolver.query(
                childUri,
                projection,
                null,
                null,
                "${DocumentsContract.Document.COLUMN_LAST_MODIFIED} DESC, " +
                    "${DocumentsContract.Document.COLUMN_DOCUMENT_ID} ASC"
            )
            if (cursor != null) {
                val idIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
                val nameIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                val mimeIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_MIME_TYPE)
                val sizeIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_SIZE)
                val modIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_LAST_MODIFIED)

                if (offset > 0) cursor.moveToPosition(offset - 1)
                var count = 0
                while (cursor.moveToNext() && count < limit) {
                    val docId = if (idIdx >= 0) cursor.getString(idIdx) else ""
                    val name = if (nameIdx >= 0) cursor.getString(nameIdx) ?: "" else ""
                    val mime = if (mimeIdx >= 0) cursor.getString(mimeIdx) else null
                    val size = if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) cursor.getLong(sizeIdx) else null
                    val modified = if (modIdx >= 0 && !cursor.isNull(modIdx)) cursor.getLong(modIdx) else null

                    val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
                    val isDirectory = mime == DocumentsContract.Document.MIME_TYPE_DIR

                    var kind = "document"
                    when {
                        isDirectory -> kind = "folder"
                        mime?.startsWith("image/") == true -> kind = "image"
                        mime?.startsWith("video/") == true -> kind = "video"
                        mime?.startsWith("audio/") == true -> kind = "audio"
                    }

                    items.add(
                        SafItem(
                            id = docId,
                            displayName = name,
                            mimeType = mime,
                            sizeBytes = size,
                            modifiedAt = modified,
                            uri = docUri.toString(),
                            mediaKind = kind,
                            isDirectory = isDirectory
                        )
                    )
                    count++
                }
            }
        } catch (e: Exception) {
            Log.e(TAG, "Erro ao listar árvore SAF", e)
        } finally {
            cursor?.close()
        }

        return items
    }

    /**
     * Verifica se o provider da árvore suporta eliminação.
     */
    fun supportsDelete(treeUri: Uri, documentUri: Uri): Boolean {
        return try {
            context.contentResolver.query(
                documentUri,
                arrayOf(DocumentsContract.Document.COLUMN_FLAGS),
                null, null, null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val flagsIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_FLAGS)
                    if (flagsIdx >= 0) {
                        val flags = cursor.getInt(flagsIdx)
                        (flags and DocumentsContract.Document.FLAG_SUPPORTS_DELETE) != 0
                    } else {
                        false
                    }
                } else {
                    false
                }
            } ?: false
        } catch (e: Exception) {
            Log.w(TAG, "Falha ao verificar suporte de eliminação: ${e.message}")
            false
        }
    }

    /** Excluir um documento via SAF (se suportado). */
    fun deleteDocument(documentUri: Uri): Boolean {
        return try {
            DocumentsContract.deleteDocument(context.contentResolver, documentUri)
            true
        } catch (e: Exception) {
            Log.e(TAG, "Falha ao deletar documento SAF", e)
            false
        }
    }

    data class SafItem(
        val id: String,
        val displayName: String,
        val mimeType: String?,
        val sizeBytes: Long?,
        val modifiedAt: Long?,
        val uri: String,
        val mediaKind: String,
        val isDirectory: Boolean = false
    )
}
