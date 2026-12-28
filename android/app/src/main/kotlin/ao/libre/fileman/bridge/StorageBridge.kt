package ao.libre.fileman.bridge

import android.app.Activity
import android.content.Intent
import android.graphics.BitmapFactory
import android.net.Uri
import java.io.File
import java.io.InputStream
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import ao.libre.fileman.storage.MediaStoreInventory
import ao.libre.fileman.storage.AppStorageStats
import ao.libre.fileman.storage.FileHasher
import ao.libre.fileman.storage.InstalledAppsInventory
import ao.libre.fileman.storage.OwnStorageInventory
import ao.libre.fileman.storage.SafDocumentTreeInventory
import ao.libre.fileman.storage.StorageVolumeStats
import ao.libre.fileman.storage.ThumbnailLoader
import ao.libre.fileman.cleanup.MediaStoreTrashAdapter
import ao.libre.fileman.cleanup.RemovalTargets
import ao.libre.fileman.ocr.PdfPageRenderer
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
    private val installedApps: InstalledAppsInventory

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
        installedApps = InstalledAppsInventory(activity.applicationContext)
        // Cópias que ficaram se a aplicação foi terminada a meio de uma leitura.
        activity.cacheDir.listFiles { file -> file.name.startsWith("ocr_") }
            ?.forEach { it.delete() }
    }

    companion object {
        private const val MAX_OCR_PIXELS = 64_000_000L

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
                val offset = call.argument<Int>("offset") ?: 0
                val whatsappOnly = call.argument<Boolean>("whatsappOnly") ?: false
                val relativePath = call.argument<String>("relativePath")
                val minSizeBytes = call.argument<Number>("minSizeBytes")?.toLong()
                val modifiedAfterMs = call.argument<Number>("modifiedAfterMs")?.toLong()
                val sortBySize = call.argument<Boolean>("sortBySize") ?: false
                val items = mediaInventory.queryMedia(
                    mediaType = mediaType,
                    limit = limit,
                    offset = offset,
                    whatsappOnly = whatsappOnly,
                    relativePath = relativePath,
                    minSizeBytes = minSizeBytes,
                    modifiedAfterMs = modifiedAfterMs,
                    sortBySize = sortBySize
                )
                result.success(items.map { itemToMap(it) })
            }
            "hashFile" -> {
                val uri = Uri.parse(call.argument<String>("uri") ?: "")
                val maxBytes = call.argument<Number>("maxBytes")?.toLong() ?: 0L
                val algorithm = call.argument<String>("algorithm") ?: "SHA-256"
                Thread {
                    val hashResult = FileHasher.hash(
                        activity.contentResolver, uri, maxBytes, algorithm
                    )
                    activity.runOnUiThread {
                        result.success(
                            mapOf(
                                "hash" to hashResult.hash,
                                "bytesRead" to hashResult.bytesRead,
                                "truncated" to hashResult.truncated,
                                "error" to hashResult.error
                            )
                        )
                    }
                }.start()
            }
            "loadThumbnail" -> {
                val uri = Uri.parse(call.argument<String>("uri") ?: "")
                val size = call.argument<Int>("size") ?: 256
                Thread {
                    val bytes = ThumbnailLoader.load(activity.contentResolver, uri, size)
                    activity.runOnUiThread { result.success(bytes) }
                }.start()
            }
            "trashUris" -> {
                val uris = call.argument<List<String>>("uris") ?: emptyList()
                val uriObjects = uris.map { Uri.parse(it) }
                val launched = trashAdapter.trashUris(uriObjects) { trashResults ->
                    LogBridge.d("trashUris submitted: ${trashResults.size} URI(s)")
                }
                result.success(mapOf("launched" to launched, "count" to uriObjects.size))
            }
            "deleteUrisPermanently" -> {
                val uris = call.argument<List<String>>("uris") ?: emptyList()
                val uriObjects = uris.map { Uri.parse(it) }
                val launched = trashAdapter.deleteUrisPermanently(uriObjects) { deleteResults ->
                    LogBridge.d("deleteUrisPermanently submitted: ${deleteResults.size} URI(s)")
                }
                result.success(mapOf("launched" to launched, "count" to uriObjects.size))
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
            "openSystemStorageSettings" -> {
                appStats.openSystemStorageSettings()
                result.success(null)
            }
            "hasUsageAccess" -> {
                result.success(appStats.hasUsageAccess())
            }
            "getAppsTotalBytes" -> {
                Thread {
                    val bytes = appStats.getAppsTotalBytes()
                    activity.runOnUiThread { result.success(bytes) }
                }.start()
            }
            "openUsageAccessSettings" -> {
                appStats.openUsageAccessSettings()
                result.success(null)
            }
            "openTrash" -> {
                result.success(appStats.openTrash())
            }
            "listInstalledApps" -> {
                val includeSystem = call.argument<Boolean>("includeSystem") ?: false
                Thread {
                    val apps = installedApps.listApps(includeSystem)
                    val payload = apps.map {
                        val cache = appStats.getCacheInfo(it.packageName)
                        mapOf(
                            "packageName" to it.packageName,
                            "label" to it.label,
                            "versionName" to it.versionName,
                            "isSystem" to it.isSystem,
                            "apkSizeBytes" to it.apkSizeBytes,
                            "cacheBytes" to cache.cacheBytes,
                            "cacheSource" to cache.source,
                            "installedAtMs" to it.installedAtMs,
                            "updatedAtMs" to it.updatedAtMs
                        )
                    }
                    activity.runOnUiThread { result.success(payload) }
                }.start()
            }
            "isPackageInstalled" -> {
                val packageName = call.argument<String>("packageName") ?: ""
                result.success(installedApps.isPackageInstalled(packageName))
            }
            "getOwnStorageInfo" -> {
                Thread {
                    val own = OwnStorageInventory.get(activity.applicationContext)
                    activity.runOnUiThread {
                        result.success(
                            mapOf(
                                "cacheBytes" to own.cacheBytes,
                                "externalCacheBytes" to own.externalCacheBytes,
                                "filesBytes" to own.filesBytes,
                                "apkBytes" to own.apkBytes
                            )
                        )
                    }
                }.start()
            }
            "clearOwnCache" -> {
                Thread {
                    val freed = OwnStorageInventory.clearCache(activity.applicationContext)
                    val own = OwnStorageInventory.get(activity.applicationContext)
                    activity.runOnUiThread {
                        result.success(
                            mapOf(
                                "freedBytes" to freed,
                                "cacheBytes" to own.cacheBytes,
                                "externalCacheBytes" to own.externalCacheBytes,
                                "filesBytes" to own.filesBytes,
                                "apkBytes" to own.apkBytes
                            )
                        )
                    }
                }.start()
            }
            "copyUriToTempFile" -> {
                val uriString = call.argument<String>("uri") ?: ""
                val uri = Uri.parse(uriString)
                if (uriString.isEmpty() || uri.scheme == null) {
                    result.error("INVALID_URI", "URI inválida para leitura", null)
                    return
                }
                // Fora da thread principal: o reconhecimento lê muitos ficheiros.
                Thread {
                    try {
                        val input = activity.contentResolver.openInputStream(uri)
                            ?: throw java.io.FileNotFoundException("URI inacessível")
                        val tempFile = File.createTempFile("ocr_", ".tmp", activity.cacheDir)
                        try {
                            input.use { inp -> tempFile.outputStream().use { inp.copyTo(it) } }
                            requireReadableSize(tempFile)
                        } catch (e: Exception) {
                            tempFile.delete()
                            throw e
                        }
                        activity.runOnUiThread { result.success(tempFile.absolutePath) }
                    } catch (e: Exception) {
                        activity.runOnUiThread {
                            result.error("READ_FAILED", "Falha ao ler URI: ${e.message}", null)
                        }
                    }
                }.start()
            }
            "renderPdfPageToTempFile" -> {
                val uri = Uri.parse(call.argument<String>("uri") ?: "")
                if (uri.scheme == null) {
                    result.error("INVALID_URI", "URI inválida para leitura", null)
                    return
                }
                Thread {
                    try {
                        val page = PdfPageRenderer.renderFirstPage(activity, uri)
                        activity.runOnUiThread { result.success(page.absolutePath) }
                    } catch (e: SecurityException) {
                        activity.runOnUiThread {
                            result.error("PDF_PROTECTED", "O PDF está protegido", null)
                        }
                    } catch (e: Exception) {
                        activity.runOnUiThread {
                            result.error("READ_FAILED", "Não foi possível ler o PDF", null)
                        }
                    }
                }.start()
            }
            "resolveRemovalTargets" -> {
                val uris = call.argument<List<String>>("uris") ?: emptyList()
                Thread {
                    try {
                        val targets = RemovalTargets(activity.applicationContext).resolve(uris)
                        activity.runOnUiThread { result.success(targets) }
                    } catch (e: Exception) {
                        activity.runOnUiThread { result.error("RESOLVE_FAILED", e.message, null) }
                    }
                }.start()
            }
            "isManageExternalStorageGranted" -> {
                result.success(permissions.isManageExternalStorageGranted())
            }
            "openAllFilesAccessSettings" -> {
                permissions.openAllFilesAccessSettings()
                result.success(null)
            }
            "openMedia" -> {
                val uri = Uri.parse(call.argument<String>("uri") ?: "")
                val mimeType = call.argument<String>("mimeType") ?: "*/*"
                try {
                    val viewUri = if (uri.scheme == "file") {
                        androidx.core.content.FileProvider.getUriForFile(
                            activity,
                            "${activity.packageName}.files",
                            File(uri.path ?: "")
                        )
                    } else uri
                    val intent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(viewUri, mimeType)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    activity.startActivity(intent)
                    result.success(null)
                } catch (error: Exception) {
                    result.error("OPEN_FAILED", error.message ?: "Não há app para abrir este ficheiro", null)
                }
            }
            "deleteSharedFiles" -> {
                if (!permissions.isManageExternalStorageGranted()) {
                    result.error("PERMISSION_DENIED", "O acesso completo foi revogado.", null)
                    return
                }
                // Fora da thread principal: podem ser centenas de ficheiros.
                Thread {
                    try {
                        val roots = (activity.getSystemService(android.content.Context.STORAGE_SERVICE) as android.os.storage.StorageManager)
                            .storageVolumes.mapNotNull { it.directory }.map { it.canonicalFile }
                        val results = (call.argument<List<String>>("uris") ?: emptyList()).map { rawUri ->
                            val uri = Uri.parse(rawUri)
                            val file = if (uri.scheme == "file") File(uri.path ?: "").canonicalFile else null
                            val allowed = file != null && roots.any { root ->
                                file.path.startsWith(root.path + File.separator) &&
                                    !file.path.contains("/Android/data/") &&
                                    !file.path.contains("/Android/obb/")
                            }
                            val deleted = allowed && file!!.isFile && file.delete()
                            mapOf(
                                "uri" to rawUri,
                                "success" to deleted,
                                "errorCode" to if (deleted) null else "NOT_DELETED",
                                "errorMessage" to if (deleted) null else "Ficheiro não acessível ou eliminado.",
                            )
                        }
                        activity.runOnUiThread { result.success(results) }
                    } catch (e: Exception) {
                        activity.runOnUiThread { result.error("DELETE_FAILED", e.message, null) }
                    }
                }.start()
            }
            "queryAllSharedFiles" -> {
                if (!permissions.isManageExternalStorageGranted()) {
                    result.error("PERMISSION_DENIED", "Ativa o acesso a todos os ficheiros nas Definições.", null)
                    return
                }
                result.success(null)
                Thread {
                    val mimeMap = android.webkit.MimeTypeMap.getSingleton()
                    val storageManager = activity.getSystemService(android.content.Context.STORAGE_SERVICE) as android.os.storage.StorageManager
                    val roots = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.R) {
                        storageManager.storageVolumes.mapNotNull { it.directory }
                    } else {
                        listOf(android.os.Environment.getExternalStorageDirectory())
                    }.distinctBy { it.absolutePath }
                    var batch = ArrayList<Map<String, Any?>>(250)
                    fun emitPage(done: Boolean) {
                        val payload = mapOf("items" to ArrayList(batch), "done" to done)
                        batch = ArrayList(250)
                        activity.runOnUiThread { channel.invokeMethod("onAllFilesPage", payload) }
                    }
                    try {
                    roots.asSequence().flatMap { root ->
                        root.walkTopDown().filter {
                            // Os itens da Reciclagem já foram apagados pela pessoa.
                            it.isFile && it.canRead() && !it.name.startsWith(".trashed-")
                        }
                    }.forEach { file ->
                            val extension = file.extension.lowercase()
                            val mime = mimeMap.getMimeTypeFromExtension(extension)
                            val kind = when {
                                mime?.startsWith("image/") == true -> "image"
                                mime?.startsWith("video/") == true -> "video"
                                mime?.startsWith("audio/") == true -> "audio"
                                else -> "document"
                            }
                            val path = file.absolutePath
                            batch.add(mapOf(
                                "id" to path,
                                "displayName" to file.name,
                                "sizeBytes" to file.length(),
                                "mimeType" to mime,
                                "modifiedAt" to file.lastModified(),
                                "uri" to android.net.Uri.fromFile(file).toString(),
                                "relativePath" to path.removePrefix(roots.firstOrNull { path.startsWith(it.absolutePath) }?.absolutePath ?: "").trimStart('/'),
                                "mediaKind" to kind,
                                "sourceKind" to if (path.contains("/Android/media/com.whatsapp/", ignoreCase = true)) "whatsapp" else "all_files"
                            ))
                            if (batch.size >= 250) emitPage(false)
                        }
                        emitPage(true)
                    } catch (error: Exception) {
                        activity.runOnUiThread {
                            channel.invokeMethod("onAllFilesPage", mapOf("error" to (error.message ?: "Falha ao percorrer armazenamento")))
                        }
                    }
                }.start()
            }
            "getVolumes" -> {
                val volumes = StorageVolumeStats.getVolumes(activity.applicationContext)
                result.success(
                    volumes.map {
                        mapOf(
                            "id" to it.id,
                            "displayName" to it.displayName,
                            "totalBytes" to it.totalBytes,
                            "freeBytes" to it.freeBytes,
                            "mounted" to it.mounted,
                            "kind" to it.kind
                        )
                    }
                )
            }
            // --- SAF ---
            "safOpenTreePicker" -> {
                val initialUriString = call.argument<String>("initialUri")
                val initialUri = if (initialUriString != null) Uri.parse(initialUriString) else null
                safInventory.openDocumentTreePicker(initialUri)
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
            "safListChildren" -> {
                val treeUriString = call.argument<String>("treeUri") ?: null
                val parentDocumentUriString = call.argument<String>("parentDocumentUri") ?: null
                val limit = call.argument<Int>("limit") ?: 200
                val offset = call.argument<Int>("offset") ?: 0
                val treeUri = if (treeUriString != null) Uri.parse(treeUriString) else lastTreeUri
                if (treeUri == null) {
                    result.error("NO_TREE_URI", "Nenhuma árvore SAF selecionada", null)
                    return@onMethodCall
                }
                lastTreeUri = treeUri
                val parentUri = if (parentDocumentUriString != null) {
                    Uri.parse(parentDocumentUriString)
                } else {
                    null
                }
                val items = safInventory.listChildren(treeUri, parentUri, limit, offset)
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
        val trashPayload = trashAdapter.handleActivityResult(requestCode, resultCode)
        if (trashPayload != null) {
            LogBridge.d("Trash/delete resultCode=$resultCode payload=$trashPayload")
            channel.invokeMethod("onTrashResult", trashPayload)
            return
        }

        when (requestCode) {
            SafDocumentTreeInventory.REQUEST_OPEN_TREE -> {
                val treeUri = safInventory.onTreeResult(resultCode, data)
                if (treeUri != null) {
                    lastTreeUri = treeUri
                    LogBridge.d("SAF tree selected: $treeUri")
                    channel.invokeMethod(
                        "onSafTreeSelected",
                        mapOf("treeUri" to treeUri.toString())
                    )
                }
            }
        }
    }

    /** Notifica o Flutter quando o utilizador responde ao pedido de permissões. */
    fun onRequestPermissionsResult(
        requestCode: Int,
        @Suppress("UNUSED_PARAMETER") requestedPermissions: Array<out String>,
        @Suppress("UNUSED_PARAMETER") grantResults: IntArray
    ) {
        val state = permissions.checkMediaPermissions()
        channel.invokeMethod(
            "onPermissionsResult",
            mapOf(
                "requestCode" to requestCode,
                "state" to permissionStateToMap(state)
            )
        )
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
            "relativePath" to item.relativePath,
            "uri" to item.uri,
            "isTrashed" to item.isTrashed,
            "width" to item.width,
            "height" to item.height,
            "durationMs" to item.durationMs,
            "mediaKind" to item.mediaKind,
            "sourceKind" to item.sourceKind,
            "volumeName" to item.volumeName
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
            "mediaKind" to item.mediaKind,
            "isDirectory" to item.isDirectory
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

    /** Uma imagem com dimensões enormes esgotava a memória ao ser lida. */
    private fun requireReadableSize(image: File) {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(image.path, bounds)
        if (bounds.outWidth.toLong() * bounds.outHeight > MAX_OCR_PIXELS) {
            throw java.io.IOException("Imagem demasiado grande")
        }
    }
}

object LogBridge {
    fun d(msg: String) {
        android.util.Log.d("StorageBridge", msg)
    }
}
