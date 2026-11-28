package ao.libre.fileman.storage

import android.content.Context
import android.util.Log
import java.io.File

/**
 * Estatísticas e limpeza da cache da própria aplicação.
 *
 * Só a LIVRE pode ler e limpar a sua própria cache. Dados/cache de outras apps
 * não são acessíveis sem PACKAGE_USAGE_STATS (permissão especial não pedida).
 */
object OwnStorageInventory {

    private const val TAG = "OwnStorageInventory"
    private const val MAX_DEPTH = 24

    data class OwnStorage(
        val cacheBytes: Long,
        val externalCacheBytes: Long,
        val filesBytes: Long,
        val apkBytes: Long
    ) {
        val totalBytes: Long
            get() = cacheBytes + externalCacheBytes + filesBytes + apkBytes
    }

    fun get(context: Context): OwnStorage {
        return OwnStorage(
            cacheBytes = dirSize(context.cacheDir, 0),
            externalCacheBytes = dirSize(context.externalCacheDir, 0),
            filesBytes = dirSize(context.filesDir, 0),
            apkBytes = apkSize(context)
        )
    }

    /**
     * Limpa apenas os conteúdos de cacheDir e externalCacheDir.
     * Não toca em filesDir, bases de dados, preferências nem codeCacheDir.
     *
     * @return bytes efetivamente libertados.
     */
    fun clearCache(context: Context): Long {
        val before = dirSize(context.cacheDir, 0) + dirSize(context.externalCacheDir, 0)
        deleteChildren(context.cacheDir, 0)
        deleteChildren(context.externalCacheDir, 0)
        val after = dirSize(context.cacheDir, 0) + dirSize(context.externalCacheDir, 0)
        return (before - after).coerceAtLeast(0L)
    }

    private fun apkSize(context: Context): Long {
        return try {
            val appInfo = context.applicationInfo
            val paths = ArrayList<String>()
            (appInfo.publicSourceDir ?: appInfo.sourceDir)?.let { paths.add(it) }
            appInfo.splitPublicSourceDirs?.forEach { split ->
                if (split != null) paths.add(split)
            }
            paths.sumOf { path ->
                val file = File(path)
                if (file.exists()) file.length() else 0L
            }
        } catch (e: Exception) {
            Log.w(TAG, "Falha ao calcular APK: ${e.message}")
            0L
        }
    }

    private fun dirSize(dir: File?, depth: Int): Long {
        if (dir == null || depth > MAX_DEPTH) return 0L
        if (!dir.exists()) return 0L
        if (dir.isFile) return dir.length()

        val children = try {
            dir.listFiles()
        } catch (e: Exception) {
            null
        } ?: return 0L

        var total = 0L
        for (child in children) {
            total += if (child.isDirectory) {
                dirSize(child, depth + 1)
            } else {
                try {
                    child.length()
                } catch (e: Exception) {
                    0L
                }
            }
        }
        return total
    }

    private fun deleteChildren(dir: File?, depth: Int) {
        if (dir == null || depth > MAX_DEPTH) return
        if (!dir.exists() || !dir.isDirectory) return

        val children = try {
            dir.listFiles()
        } catch (e: Exception) {
            null
        } ?: return

        for (child in children) {
            try {
                if (child.isDirectory) {
                    deleteChildren(child, depth + 1)
                    child.delete()
                } else {
                    child.delete()
                }
            } catch (e: Exception) {
                Log.w(TAG, "Falha ao apagar ${child.absolutePath}: ${e.message}")
            }
        }
    }
}
