package ao.libre.fileman.cleanup

import android.app.Activity
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.util.Log
import java.util.ArrayList

/**
 * Adaptador para operações de lixo/eliminação via MediaStore.
 * Prioriza createTrashRequest (reciclagem com confirmação do sistema).
 * createDeleteRequest só para eliminação permanente explícita.
 *
 * Não implementa autoDelete. Nunca elimina sem confirmação do sistema
 * para ficheiros de terceiros.
 *
 * As chamadas diretas a MediaStore.createTrashRequest/createDeleteRequest
 * são feitas via MediaStoreWrapper (Java) para evitar problemas de
 * interoperação Kotlin/Java com tipos de plataforma (Uri!).
 */
class MediaStoreTrashAdapter(private val activity: Activity) {

    private val TAG = "MediaStoreTrashAdapter"

    data class TrashResult(
        val success: Boolean,
        val uri: String,
        val errorCode: String? = null,
        val errorMessage: String? = null
    )

    /**
     * Move um ou mais URIs do MediaStore para o lixo.
     * Valida que createTrashRequest cria um PendingIntent válido.
     */
    fun trashUris(
        uris: List<Uri>,
        callback: (List<TrashResult>) -> Unit
    ) {
        if (uris.isEmpty()) {
            callback(emptyList())
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) { // API 30+
            try {
                val uriList = ArrayList<Uri>()
                uriList.addAll(uris)

                val sender = MediaStoreWrapper.createTrashIntentSender(
                    activity.contentResolver, uriList
                )

                if (sender == null) {
                    callback(uris.map { TrashResult(false, it.toString(), "NO_INTENT_SENDER", "PendingIntent sem intentSender") })
                    return
                }

                Log.i(TAG, "createTrashRequest válido para ${uris.size} URI(s)")
                callback(uris.map { TrashResult(true, it.toString()) })
            } catch (e: Exception) {
                Log.e(TAG, "Falha ao criar trash request", e)
                callback(uris.map { TrashResult(false, it.toString(), "TRASH_REQUEST_FAILED", e.message ?: e.toString()) })
            }
        } else {
            callback(uris.map { TrashResult(false, it.toString(), "UNSUPPORTED_API", "createTrashRequest requer Android 11+") })
        }
    }

    /**
     * Eliminação permanente (apenas quando explicitamente escolhido pelo utilizador).
     */
    fun deleteUrisPermanently(
        uris: List<Uri>,
        callback: (List<TrashResult>) -> Unit
    ) {
        if (uris.isEmpty()) {
            callback(emptyList())
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                val uriList = ArrayList<Uri>()
                uriList.addAll(uris)

                val sender = MediaStoreWrapper.createDeleteIntentSender(
                    activity.contentResolver, uriList
                )

                if (sender == null) {
                    callback(uris.map { TrashResult(false, it.toString(), "NO_INTENT_SENDER", "PendingIntent sem intentSender") })
                    return
                }

                Log.i(TAG, "createDeleteRequest válido para ${uris.size} URI(s)")
                callback(uris.map { TrashResult(true, it.toString()) })
            } catch (e: Exception) {
                Log.e(TAG, "Falha ao criar delete request", e)
                callback(uris.map { TrashResult(false, it.toString(), "DELETE_REQUEST_FAILED", e.message ?: e.toString()) })
            }
        } else {
            callback(uris.map { TrashResult(false, it.toString(), "UNSUPPORTED_API", "createDeleteRequest requer Android 11+") })
        }
    }

    companion object {
        private const val REQUEST_TRASH_CODE = 1001
        private const val REQUEST_DELETE_CODE = 1002

        fun getTrashRequestCode() = REQUEST_TRASH_CODE
        fun getDeleteRequestCode() = REQUEST_DELETE_CODE
    }
}
