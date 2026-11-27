package ao.libre.fileman.cleanup

import android.app.Activity
import android.net.Uri
import android.os.Build
import android.util.Log
import java.util.ArrayList

/**
 * Adaptador para operações de lixo/eliminação via MediaStore.
 *
 * Fluxo:
 *  1. Cria um PendingIntent com createTrashRequest/createDeleteRequest.
 *  2. Lança o diálogo de confirmação do sistema (startIntentSenderForResult).
 *  3. O resultado chega a onActivityResult e é devolvido ao Flutter via
 *     onTrashResult no MethodChannel.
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

    private var pendingTrashUris: List<Uri> = emptyList()
    private var pendingDeleteUris: List<Uri> = emptyList()

    data class TrashResult(
        val success: Boolean,
        val uri: String,
        val errorCode: String? = null,
        val errorMessage: String? = null
    )

    /**
     * Pede ao sistema para mover um ou mais URIs do MediaStore para o lixo.
     *
     * @return true se o diálogo do sistema foi lançado; false se não foi possível.
     */
    fun trashUris(
        uris: List<Uri>,
        callback: (List<TrashResult>) -> Unit
    ): Boolean {
        if (uris.isEmpty()) {
            callback(emptyList())
            return false
        }

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            callback(
                uris.map {
                    TrashResult(
                        false, it.toString(), "UNSUPPORTED_API",
                        "createTrashRequest requer Android 11+"
                    )
                }
            )
            return false
        }

        return try {
            val uriList = ArrayList<Uri>().apply { addAll(uris) }
            val sender = MediaStoreWrapper.createTrashIntentSender(
                activity.contentResolver, uriList
            )

            if (sender == null) {
                callback(
                    uris.map {
                        TrashResult(false, it.toString(), "NO_INTENT_SENDER", "PendingIntent sem intentSender")
                    }
                )
                return false
            }

            pendingTrashUris = uris
            MediaStoreWrapper.startIntentSenderForResult(
                activity, sender, REQUEST_TRASH_CODE
            )
            Log.i(TAG, "Diálogo de lixo lançado para ${uris.size} URI(s)")
            callback(uris.map { TrashResult(true, it.toString()) })
            true
        } catch (e: Exception) {
            pendingTrashUris = emptyList()
            Log.e(TAG, "Falha ao lançar trash request", e)
            callback(
                uris.map {
                    TrashResult(false, it.toString(), "TRASH_REQUEST_FAILED", e.message ?: e.toString())
                }
            )
            false
        }
    }

    /**
     * Eliminação permanente (apenas quando explicitamente escolhido pelo utilizador).
     *
     * @return true se o diálogo do sistema foi lançado; false se não foi possível.
     */
    fun deleteUrisPermanently(
        uris: List<Uri>,
        callback: (List<TrashResult>) -> Unit
    ): Boolean {
        if (uris.isEmpty()) {
            callback(emptyList())
            return false
        }

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            callback(
                uris.map {
                    TrashResult(
                        false, it.toString(), "UNSUPPORTED_API",
                        "createDeleteRequest requer Android 11+"
                    )
                }
            )
            return false
        }

        return try {
            val uriList = ArrayList<Uri>().apply { addAll(uris) }
            val sender = MediaStoreWrapper.createDeleteIntentSender(
                activity.contentResolver, uriList
            )

            if (sender == null) {
                callback(
                    uris.map {
                        TrashResult(false, it.toString(), "NO_INTENT_SENDER", "PendingIntent sem intentSender")
                    }
                )
                return false
            }

            pendingDeleteUris = uris
            MediaStoreWrapper.startIntentSenderForResult(
                activity, sender, REQUEST_DELETE_CODE
            )
            Log.i(TAG, "Diálogo de eliminação lançado para ${uris.size} URI(s)")
            callback(uris.map { TrashResult(true, it.toString()) })
            true
        } catch (e: Exception) {
            pendingDeleteUris = emptyList()
            Log.e(TAG, "Falha ao lançar delete request", e)
            callback(
                uris.map {
                    TrashResult(false, it.toString(), "DELETE_REQUEST_FAILED", e.message ?: e.toString())
                }
            )
            false
        }
    }

    /**
     * Constrói o payload para o Flutter quando o diálogo do sistema termina.
     * Retorna null se o requestCode não for de lixo/eliminação.
     */
    fun handleActivityResult(requestCode: Int, resultCode: Int): Map<String, Any?>? {
        val uris = when (requestCode) {
            REQUEST_TRASH_CODE -> pendingTrashUris
            REQUEST_DELETE_CODE -> pendingDeleteUris
            else -> return null
        }
        if (uris.isEmpty()) return null

        val success = resultCode == Activity.RESULT_OK
        val results = uris.map {
            TrashResult(
                success = success,
                uri = it.toString(),
                errorCode = if (success) null else "USER_CANCELLED",
                errorMessage = if (success) null else "Operação cancelada pelo utilizador"
            )
        }

        if (requestCode == REQUEST_TRASH_CODE) {
            pendingTrashUris = emptyList()
        } else {
            pendingDeleteUris = emptyList()
        }

        return mapOf(
            "requestCode" to requestCode,
            "success" to success,
            "count" to uris.size,
            "results" to results.map {
                mapOf(
                    "uri" to it.uri,
                    "success" to it.success,
                    "errorCode" to it.errorCode,
                    "errorMessage" to it.errorMessage
                )
            }
        )
    }

    companion object {
        private const val REQUEST_TRASH_CODE = 1001
        private const val REQUEST_DELETE_CODE = 1002

        fun getTrashRequestCode() = REQUEST_TRASH_CODE
        fun getDeleteRequestCode() = REQUEST_DELETE_CODE
    }
}
