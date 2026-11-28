package ao.libre.fileman.storage

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.util.Log

/**
 * Leitura de estatísticas de armazenamento de aplicações e intents oficiais do sistema.
 *
 * Não acede a dados privados de outras apps nem promete limpar cache de terceiros.
 * Para Android 13+, a leitura exata de cache de terceiros requer PACKAGE_USAGE_STATS
 * (permissão especial não solicitada por defeito) ou apenas abrir definições do SO.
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

    /**
     * Obtém estatísticas de armazenamento de um pacote.
     * Sem PACKAGE_USAGE_STATS, retorna source="unknown" com capacidade para abrir definições.
     */
    fun getAppStorageInfo(packageName: String): AppInfo {
        // Nota: leitura exata de cache de terceiros requer permissão especial
        // PACKAGE_USAGE_STATS que não solicitamos por defeito (princípio de least privilege).
        // Retornamos "unknown" e direcionamos o utilizador para as definições do SO.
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

    /**
     * Abre a página oficial de definições de armazenamento da aplicação (ex.: Chrome).
     * Não limpa nada diretamente — apenas encaminha o utilizador ao SO.
     */
    fun openAppStorageSettings(packageName: String) {
        val intent = Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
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
            Intent(android.provider.Settings.ACTION_INTERNAL_STORAGE_SETTINGS)
        } else {
            Intent(android.provider.Settings.ACTION_SETTINGS)
        }
        try {
            activity.startActivity(intent)
        } catch (e: Exception) {
            Log.w(TAG, "Definições de armazenamento indisponíveis: ${e.message}")
            activity.startActivity(Intent(android.provider.Settings.ACTION_SETTINGS))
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
