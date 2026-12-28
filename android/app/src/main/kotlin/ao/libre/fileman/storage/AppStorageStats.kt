package ao.libre.fileman.storage

import android.app.Activity
import android.app.AppOpsManager
import android.app.usage.StorageStatsManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Process
import android.os.storage.StorageManager
import android.provider.Settings
import android.util.Log

/**
 * Leitura de estatísticas de armazenamento de aplicações e intents oficiais do sistema.
 *
 * A cache de outras apps só é medida quando o utilizador concede acesso de
 * utilização (PACKAGE_USAGE_STATS via AppOps). Sem esse acesso devolvemos
 * null/"unavailable" — nunca zero — e mantemos o atalho para as definições.
 * A Espaceiro nunca limpa cache de terceiros por conta própria.
 */
class AppStorageStats(private val context: Context, private val activity: Activity) {

    private val TAG = "AppStorageStats"

    data class AppInfo(
        val packageName: String,
        val label: String?,
        val totalBytes: Long?,
        val dataBytes: Long?,
        val cacheBytes: Long?,
        val source: String, // "system", "estimated", "unknown"
        val capability: String // "ownCacheCleanup", "systemCacheIntent", "openAppStorageSettings", "unsupported"
    )

    data class CacheInfo(val cacheBytes: Long?, val source: String)

    /** O acesso de utilização está concedido? */
    fun hasUsageAccess(): Boolean {
        return try {
            val appOps = context.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
            val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                appOps.unsafeCheckOpNoThrow(
                    AppOpsManager.OPSTR_GET_USAGE_STATS,
                    Process.myUid(),
                    context.packageName
                )
            } else {
                @Suppress("DEPRECATION")
                appOps.checkOpNoThrow(
                    AppOpsManager.OPSTR_GET_USAGE_STATS,
                    Process.myUid(),
                    context.packageName
                )
            }
            mode == AppOpsManager.MODE_ALLOWED
        } catch (e: Exception) {
            Log.w(TAG, "Falha ao verificar acesso de utilização: ${e.message}")
            false
        }
    }

    /**
     * Cache de uma app. Requer Android 8+ e acesso de utilização; caso contrário
     * devolve null com source="unavailable".
     */
    fun getCacheInfo(packageName: String): CacheInfo {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || !hasUsageAccess()) {
            return CacheInfo(null, "unavailable")
        }
        return try {
            val uid = context.packageManager.getApplicationInfo(packageName, 0).uid
            val manager = context.getSystemService(Context.STORAGE_STATS_SERVICE) as? StorageStatsManager
                ?: return CacheInfo(null, "unavailable")
            val stats = manager.queryStatsForUid(StorageManager.UUID_DEFAULT, uid)
            CacheInfo(stats.cacheBytes, "system")
        } catch (e: Exception) {
            Log.w(TAG, "Cache indisponível para $packageName: ${e.message}")
            CacheInfo(null, "unavailable")
        }
    }

    /**
     * Espaço ocupado por todas as aplicações e respectivos dados (que já incluem
     * a cache). Devolve null quando não é possível medir. Pode demorar: não
     * chamar na thread principal.
     */
    fun getAppsTotalBytes(): Long? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || !hasUsageAccess()) return null
        return try {
            val manager = context.getSystemService(StorageStatsManager::class.java)
            val stats = manager.queryStatsForUser(
                StorageManager.UUID_DEFAULT,
                Process.myUserHandle()
            )
            stats.appBytes + stats.dataBytes
        } catch (e: Exception) {
            Log.w(TAG, "Total das aplicações indisponível: ${e.message}")
            null
        }
    }

    /**
     * Obtém estatísticas de armazenamento de um pacote.
     * Sem acesso de utilização, devolve source="unknown" com capacidade para abrir definições.
     */
    fun getAppStorageInfo(packageName: String): AppInfo {
        val cache = getCacheInfo(packageName)
        if (cache.cacheBytes == null) {
            return AppInfo(
                packageName = packageName,
                label = getAppLabel(packageName),
                totalBytes = null,
                dataBytes = null,
                cacheBytes = null,
                source = "unknown",
                capability = determineCapability(packageName)
            )
        }
        return try {
            val uid = context.packageManager.getApplicationInfo(packageName, 0).uid
            val manager = context.getSystemService(Context.STORAGE_STATS_SERVICE) as StorageStatsManager
            val stats = manager.queryStatsForUid(StorageManager.UUID_DEFAULT, uid)
            AppInfo(
                packageName = packageName,
                label = getAppLabel(packageName),
                totalBytes = stats.appBytes + stats.dataBytes + stats.cacheBytes,
                dataBytes = stats.dataBytes,
                cacheBytes = stats.cacheBytes,
                source = "system",
                capability = determineCapability(packageName)
            )
        } catch (e: Exception) {
            AppInfo(
                packageName = packageName,
                label = getAppLabel(packageName),
                totalBytes = null,
                dataBytes = null,
                cacheBytes = cache.cacheBytes,
                source = cache.source,
                capability = determineCapability(packageName)
            )
        }
    }

    /** Abre a página oficial de definições de armazenamento da aplicação. */
    fun openAppStorageSettings(packageName: String) {
        val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
        intent.data = Uri.parse("package:$packageName")
        activity.startActivity(intent)
    }

    /** Abre especificamente a gestão de armazenamento do Chrome quando disponível. */
    fun openChromeStorageSettings() {
        openAppStorageSettings("com.android.chrome")
    }

    /** Abre as definições de armazenamento do Android (página oficial do SO). */
    fun openSystemStorageSettings() {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_INTERNAL_STORAGE_SETTINGS)
        } else {
            Intent(Settings.ACTION_SETTINGS)
        }
        try {
            activity.startActivity(intent)
        } catch (e: Exception) {
            Log.w(TAG, "Definições de armazenamento indisponíveis: ${e.message}")
            activity.startActivity(Intent(Settings.ACTION_SETTINGS))
        }
    }

    /** Abre o ecrã de acesso de utilização para medir cache de outras apps. */
    fun openUsageAccessSettings() {
        val intent = Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
        try {
            intent.data = Uri.parse("package:${context.packageName}")
            activity.startActivity(intent)
        } catch (e: Exception) {
            try {
                activity.startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS))
            } catch (e2: Exception) {
                Log.w(TAG, "Acesso de utilização indisponível: ${e2.message}")
                activity.startActivity(Intent(Settings.ACTION_SETTINGS))
            }
        }
    }

    /**
     * Tenta abrir a Reciclagem do sistema. Não é uma API pública garantida;
     * devolve false quando o fabricante não expõe um ecrã acessível.
     */
    fun openTrash(): Boolean {
        return try {
            val intent = Intent(Intent.ACTION_VIEW)
            intent.data = Uri.parse("content://media/external/trash")
            activity.startActivity(intent)
            true
        } catch (e: Exception) {
            Log.w(TAG, "Reciclagem indisponível: ${e.message}")
            false
        }
    }

    private fun getAppLabel(packageName: String): String? {
        return try {
            context.packageManager.getApplicationLabel(
                context.packageManager.getApplicationInfo(packageName, 0)
            ).toString()
        } catch (e: PackageManager.NameNotFoundException) {
            null
        }
    }

    private fun determineCapability(packageName: String): String {
        if (packageName == context.packageName) {
            return "ownCacheCleanup"
        }
        return "openAppStorageSettings"
    }
}
