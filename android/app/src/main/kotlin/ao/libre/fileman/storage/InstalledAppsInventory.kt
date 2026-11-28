package ao.libre.fileman.storage

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import java.io.File

/**
 * Inventário de aplicações visíveis para o utilizador.
 *
 * Não usa QUERY_ALL_PACKAGES. Declaramos no manifesto uma query para
 * ACTION_MAIN/CATEGORY_LAUNCHER, o que permite listar apps com lançador sem
 * pedir a permissão sensível de visibilidade total de pacotes.
 *
 * O tamanho apresentado é o dos APKs (base + splits). Dados e cache de outras
 * apps não são acessíveis sem PACKAGE_USAGE_STATS (permissão especial que não
 * solicitamos).
 */
class InstalledAppsInventory(private val context: Context) {

    private val TAG = "InstalledAppsInventory"

    data class InstalledApp(
        val packageName: String,
        val label: String,
        val versionName: String?,
        val isSystem: Boolean,
        val apkSizeBytes: Long?,
        val installedAtMs: Long?,
        val updatedAtMs: Long?
    )

    fun listApps(includeSystem: Boolean = false, limit: Int = 200): List<InstalledApp> {
        val packageManager = context.packageManager
        val launcherIntent = Intent(Intent.ACTION_MAIN).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
        }

        val resolveInfos = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.queryIntentActivities(
                    launcherIntent,
                    PackageManager.ResolveInfoFlags.of(0L)
                )
            } else {
                @Suppress("DEPRECATION")
                packageManager.queryIntentActivities(launcherIntent, 0)
            }
        } catch (e: Exception) {
            Log.e(TAG, "Falha ao consultar apps com lançador", e)
            emptyList()
        }

        val packageNames = LinkedHashSet<String>()
        for (info in resolveInfos) {
            val packageName = info.activityInfo?.packageName ?: continue
            packageNames.add(packageName)
        }
        // Incluir a própria LIVRE mesmo que o lançador não esteja visível.
        packageNames.add(context.packageName)

        val apps = ArrayList<InstalledApp>()
        for (packageName in packageNames) {
            try {
                val appInfo = packageManager.getApplicationInfo(packageName, 0)
                val isSystem = (appInfo.flags and android.content.pm.ApplicationInfo.FLAG_SYSTEM) != 0
                if (isSystem && !includeSystem) continue

                val label = packageManager.getApplicationLabel(appInfo).toString()
                val versionName = try {
                    packageManager.getPackageInfo(packageName, 0).versionName
                } catch (e: Exception) {
                    null
                }
                val packageInfo = try {
                    packageManager.getPackageInfo(packageName, 0)
                } catch (e: Exception) {
                    null
                }

                apps.add(
                    InstalledApp(
                        packageName = packageName,
                        label = label,
                        versionName = versionName,
                        isSystem = isSystem,
                        apkSizeBytes = apkSizeBytes(appInfo),
                        installedAtMs = packageInfo?.firstInstallTime,
                        updatedAtMs = packageInfo?.lastUpdateTime
                    )
                )
            } catch (e: PackageManager.NameNotFoundException) {
                Log.w(TAG, "Pacote não encontrado: $packageName")
            } catch (e: Exception) {
                Log.w(TAG, "Falha ao ler app $packageName: ${e.message}")
            }
        }

        apps.sortWith(
            compareByDescending<InstalledApp> { it.apkSizeBytes ?: 0L }
                .thenBy { it.label.lowercase() }
        )

        return if (apps.size > limit) ArrayList(apps.subList(0, limit)) else apps
    }

    fun isPackageInstalled(packageName: String): Boolean {
        return try {
            context.packageManager.getApplicationInfo(packageName, 0)
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun apkSizeBytes(appInfo: android.content.pm.ApplicationInfo): Long? {
        return try {
            val paths = ArrayList<String>()
            (appInfo.publicSourceDir ?: appInfo.sourceDir)?.let { paths.add(it) }
            appInfo.splitPublicSourceDirs?.forEach { split ->
                if (split != null) paths.add(split)
            }

            var total = 0L
            var found = false
            for (path in paths) {
                val file = File(path)
                if (file.exists()) {
                    total += file.length()
                    found = true
                }
            }
            if (found) total else null
        } catch (e: Exception) {
            Log.w(TAG, "Falha ao calcular APK de ${appInfo.packageName}: ${e.message}")
            null
        }
    }
}
