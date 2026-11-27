package ao.libre.fileman.storage

import android.app.Activity
import android.content.ContentResolver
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
     */
    fun openDocumentTreePicker() {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addCategory(Intent.CATEGORY_DEFAULT)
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
                // Persistir a permissão de URI para sessões futuras
                context.contentResolver.takePersistableUriPermission(
                    treeUri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                )
                Log.i(TAG, "Árvore SAF selecionada: $treeUri")
                return treeUri
            }
        }
        return null
    }

    /**
     * Lista itens de uma árvore de documentos SAF.
     * Retorna lista simples com nome, URI e tamanho (quando disponível).
     */
    fun listTreeDocuments(treeUri: Uri, limit: Int = 200): List<SafItem> {
        val resolver = context.contentResolver
        val items = ArrayList<SafItem>()

        // Documento raiz da árvore
        val rootDocId = DocumentsContract.getDocumentId(treeUri)

        // Projeção mínima de colunas
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED
        )

        // Listar filhos da raiz da árvore
        val childUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, rootDocId)

        var cursor: android.database.Cursor? = null
        try {
            cursor = resolver.query(
                childUri,
                projection,
                null,
                null,
                "${DocumentsContract.Document.COLUMN_LAST_MODIFIED} DESC"
            )
            if (cursor != null) {
                val idIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
                val nameIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                val mimeIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_MIME_TYPE)
                val sizeIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_SIZE)
                val modIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_LAST_MODIFIED)

                var count = 0
                while (cursor.moveToNext() && count < limit) {
                    val docId = if (idIdx >= 0) cursor.getString(idIdx) else ""
                    val name = if (nameIdx >= 0) cursor.getString(nameIdx) else ""
                    val mime = if (mimeIdx >= 0) cursor.getString(mimeIdx) else null
                    val size = if (sizeIdx >= 0) cursor.getLong(sizeIdx) else null
                    val modified = if (modIdx >= 0) cursor.getLong(modIdx) else null

                    // Construir URI do documento dentro da árvore
                    val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)

                    var kind = "document"
                    when {
                        mime?.startsWith("image/") == true -> kind = "image"
                        mime?.startsWith("video/") == true -> kind = "video"
                        mime?.startsWith("audio/") == true -> kind = "audio"
                    }

                    items.add(SafItem(
                        id = docId,
                        displayName = name,
                        mimeType = mime,
                        sizeBytes = size,
                        modifiedAt = modified,
                        uri = docUri.toString(),
                        mediaKind = kind
                    ))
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
        return context.contentResolver
            ?.query(
                documentUri,
                arrayOf(DocumentsContract.Document.COLUMN_FLAGS),
                null, null, null
            )?.use { cursor ->
                if (cursor != null && cursor.moveToFirst()) {
                    val flagsIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_FLAGS)
                    if (flagsIdx >= 0) {
                        val flags = cursor.getInt(flagsIdx)
                        (flags and DocumentsContract.Document.FLAG_SUPPORTS_DELETE) != 0
                    } else false
                } else false
            } ?: false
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
        val mediaKind: String
    )
}
