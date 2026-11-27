package ao.libre.fileman.bridge

import android.app.Activity
import android.content.Intent
import android.net.Uri
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import ao.libre.fileman.storage.MediaStoreInventory
import ao.libre.fileman.storage.AppStorageStats
import ao.libre.fileman.storage.SafDocumentTreeInventory
import ao.libre.fileman.cleanup.MediaStoreTrashAdapter
import ao.libre.fileman.permissions.StoragePermissions

/**
 * Bridge MethodChannel entre Flutter e código nativo Android.
 * Expõe operações de armazenamento reais (MediaStore, trash, SAF, app stats).
 *
 * Canal: ao.libre.fileman/storage
 */
class StorageBridge private constructor(
    private val binaryMessenger: BinaryMessenger,
    private val activity: Activity
) {

    private val channel: MethodChannel
    private val mediaInventory: MediaStoreInventory
    private val trashAdapter: MediaStoreTrashAdapter
    private val appStats: AppStorageStats
    private val permissions: StoragePermissions
    private val safInventory: SafDocumentTreeInventory

    // Última URI de árvore SAF selecionada pelo utilizador (memória da sessão)
    private var lastTreeUri: Uri? = null

    init {
        channel = MethodChannel(binaryMessenger, "ao.libre.fileman/storage")
        channel.setMethodCallHandler(this::onMethodCall)
        mediaInventory = MediaStoreInventory(activity.applicationContext, activity)
        trashAdapter = MediaStoreTrashAdapter(activity)
        appStats = AppStorageStats(activity.applicationContext, activity)
        permissions = StoragePermissions(activity, activity.applicationContext)
        safInventory = SafDocumentTreeInventory(activity, activity.applicationContext)
    }

    companion object {
        fun registerWith(binaryMessenger: BinaryMessenger, activity: Activity): StorageBridge {
            return StorageBridge(binaryMessenger, activity)
        }
    }

    private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "checkMediaPermissions" -> {
                val state = permissions.checkMediaPermissions()
                result.success(permissionStateToMap(state))
            }
            "requestMediaPermissions" -> {
                val code = call.argument<Int>("requestCode") ?: 2001
                permissions.requestMediaPermissions(code)
                result.success(null)
            }
            "queryMedia" -> {
                val mediaType = call.argument<String>("mediaType")
                val limit = call.argument<Int>("limit") ?: 200
                val whatsappOnly = call.argument<Boolean>("whatsappOnly") ?: false
                val items = mediaInventory.queryMedia(mediaType, limit, whatsappOnly)
                result.success(items.map { itemToMap(it) })
            }
            "trashUris" -> {
                val uris = call.argument<List<String>>("uris") ?: emptyList()
                val uriObjects = uris.map { Uri.parse(it) }
                trashAdapter.trashUris(uriObjects) { trashResults ->
                    LogBridge.d("trashUris submitted: ${trashResults.size} URI(s)")
                }
                result.success(null)
            }
            "deleteUrisPermanently" -> {
                val uris = call.argument<List<String>>("uris") ?: emptyList()
                val uriObjects = uris.map { Uri.parse(it) }
                trashAdapter.deleteUrisPermanently(uriObjects) { deleteResults ->
                    LogBridge.d("deleteUrisPermanently submitted: ${deleteResults.size} URI(s)")
                }
                result.success(null)
            }
            "getAppStorageInfo" -> {
                val packageName = call.argument<String>("packageName") ?: ""
                val info = appStats.getAppStorageInfo(packageName)
                result.success(appInfoToMap(info))
            }
            "openAppStorageSettings" -> {
                val packageName = call.argument<String>("packageName") ?: ""
                appStats.openAppStorageSettings(packageName)
                result.success(null)
            }
            "openChromeStorageSettings" -> {
                appStats.openChromeStorageSettings()
                result.success(null)
            }
            "isManageExternalStorageGranted" -> {
                result.success(permissions.isManageExternalStorageGranted())
            }
            // --- SAF ---
            "safOpenTreePicker" -> {
                safInventory.openDocumentTreePicker()
                result.success(null)
            }
            "safListTree" -> {
                val treeUriString = call.argument<String>("treeUri") ?: null
                val limit = call.argument<Int>("limit") ?: 200
                val treeUri = if (treeUriString != null) Uri.parse(treeUriString) else lastTreeUri
                if (treeUri == null) {
                    result.error("NO_TREE_URI", "Nenhuma árvore SAF selecionada", null)
                    return@onMethodCall
                }
                lastTreeUri = treeUri
                val items = safInventory.listTreeDocuments(treeUri, limit)
                result.success(items.map { safItemToMap(it) })
            }
            "safSupportsDelete" -> {
                val documentUriString = call.argument<String>("documentUri") ?: ""
                val documentUri = Uri.parse(documentUriString)
                val treeUriString = call.argument<String>("treeUri") ?: null
                val treeUri = if (treeUriString != null) Uri.parse(treeUriString) else lastTreeUri
                if (treeUri == null) {
                    result.error("NO_TREE_URI", "Nenhuma árvore SAF selecionada", null)
                    return@onMethodCall
                }
                val supports = safInventory.supportsDelete(treeUri, documentUri)
                result.success(mapOf("supportsDelete" to supports))
            }
            "safDeleteDocument" -> {
                val documentUriString = call.argument<String>("documentUri") ?: ""
                val success = safInventory.deleteDocument(Uri.parse(documentUriString))
                result.success(mapOf("success" to success))
            }
            else -> result.notImplemented()
        }
    }

    /** Encaminhar onActivityResult da Activity para tratar trash/delete e SAF. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        when (requestCode) {
            MediaStoreTrashAdapter.getTrashRequestCode() -> {
                val success = resultCode == Activity.RESULT_OK
                LogBridge.d("Trash resultCode=$resultCode success=$success")
            }
            MediaStoreTrashAdapter.getDeleteRequestCode() -> {
                val success = resultCode == Activity.RESULT_OK
                LogBridge.d("Delete resultCode=$resultCode success=$success")
            }
            SafDocumentTreeInventory.REQUEST_OPEN_TREE -> {
                val treeUri = safInventory.onTreeResult(resultCode, data)
                if (treeUri != null) {
                    lastTreeUri = treeUri
                    LogBridge.d("SAF tree selected: $treeUri")
                }
            }
        }
    }

    private fun permissionStateToMap(state: StoragePermissions.PermissionState): Map<String, Any?> {
        return mapOf(
            "granted" to state.granted,
            "limited" to state.limited,
            "denied" to state.denied,
            "shouldShowRationale" to state.shouldShowRationale,
            "apiLevel" to state.apiLevel
        )
    }

    private fun itemToMap(item: MediaStoreInventory.MediaItem): Map<String, Any?> {
        return mapOf(
            "id" to item.id,
            "displayName" to item.displayName,
            "sizeBytes" to item.sizeBytes,
            "mimeType" to item.mimeType,
            "modifiedAt" to item.modifiedAt,
            "capturedAt" to item.capturedAt,
            "addedAt" to item.addedAt,
            "bucket" to item.bucket,
            "uri" to item.uri,
            "isTrashed" to item.isTrashed,
            "width" to item.width,
            "height" to item.height,
            "durationMs" to item.durationMs,
            "mediaKind" to item.mediaKind,
            "sourceKind" to item.sourceKind
        )
    }

    private fun safItemToMap(item: SafDocumentTreeInventory.SafItem): Map<String, Any?> {
        return mapOf(
            "id" to item.id,
            "displayName" to item.displayName,
            "mimeType" to item.mimeType,
            "sizeBytes" to item.sizeBytes,
            "modifiedAt" to item.modifiedAt,
            "uri" to item.uri,
            "mediaKind" to item.mediaKind
        )
    }

    private fun appInfoToMap(info: AppStorageStats.AppInfo): Map<String, Any?> {
        return mapOf(
            "packageName" to info.packageName,
            "label" to info.label,
            "totalBytes" to info.totalBytes,
            "dataBytes" to info.dataBytes,
            "cacheBytes" to info.cacheBytes,
            "source" to info.source,
            "capability" to info.capability
        )
    }
}

object LogBridge {
    fun d(msg: String) {
        android.util.Log.d("StorageBridge", msg)
    }
}
