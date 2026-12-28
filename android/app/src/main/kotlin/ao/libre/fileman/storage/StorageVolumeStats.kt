package ao.libre.fileman.storage

import android.app.usage.StorageStatsManager
import android.content.Context
import android.os.Build
import android.os.Environment
import android.os.StatFs
import android.os.storage.StorageManager
import android.util.Log

/**
 * Estatísticas reais dos volumes de armazenamento.
 *
 * O espaço livre vem do StatFs. A capacidade do volume interno vem do
 * StorageStatsManager (Android 8+), que inclui a partição do sistema e coincide
 * com o valor das Definições; nas versões anteriores usa-se o StatFs.
 *
 * Não usa APIs privilegiadas nem MANAGE_EXTERNAL_STORAGE. Os valores são os
 * que o sistema reporta para o volume onde a app tem acesso.
 */
object StorageVolumeStats {

    private const val TAG = "StorageVolumeStats"

    data class VolumeStats(
        val id: String,
        val displayName: String,
        val totalBytes: Long,
        val freeBytes: Long,
        val mounted: Boolean,
        val kind: String
    )

    fun getVolumes(context: Context): List<VolumeStats> {
        val result = ArrayList<VolumeStats>()
        try {
            val dirs = context.getExternalFilesDirs(null)
            for ((index, dir) in dirs.withIndex()) {
                if (dir == null) continue
                val stats = statFor(dir.absolutePath) ?: continue
                val isPrimary = index == 0
                result.add(
                    VolumeStats(
                        id = if (isPrimary) "primary" else "external_$index",
                        displayName = if (isPrimary) {
                            "Armazenamento interno"
                        } else {
                            "Armazenamento externo ${index}"
                        },
                        totalBytes = if (isPrimary) {
                            deviceCapacity(context, stats.first)
                        } else {
                            stats.first
                        },
                        freeBytes = stats.second,
                        mounted = Environment.getExternalStorageState() == Environment.MEDIA_MOUNTED,
                        kind = if (isPrimary) "internal" else "external"
                    )
                )
            }
        } catch (e: Exception) {
            Log.e(TAG, "Falha ao obter volumes", e)
        }

        // Fallback: pelo menos o volume primário.
        if (result.isEmpty()) {
            val stats = statFor(Environment.getExternalStorageDirectory().absolutePath)
            if (stats != null) {
                result.add(
                    VolumeStats(
                        id = "primary",
                        displayName = "Armazenamento interno",
                        totalBytes = deviceCapacity(context, stats.first),
                        freeBytes = stats.second,
                        mounted = Environment.getExternalStorageState() == Environment.MEDIA_MOUNTED,
                        kind = "internal"
                    )
                )
            }
        }
        return result
    }

    private fun deviceCapacity(context: Context, partitionBytes: Long): Long {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return partitionBytes
        return try {
            val manager = context.getSystemService(StorageStatsManager::class.java)
            maxOf(manager.getTotalBytes(StorageManager.UUID_DEFAULT), partitionBytes)
        } catch (e: Exception) {
            Log.w(TAG, "Capacidade do telefone indisponível: ${e.message}")
            partitionBytes
        }
    }

    private fun statFor(path: String): Pair<Long, Long>? {
        return try {
            val stat = StatFs(path)
            val total: Long
            val free: Long
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.JELLY_BEAN_MR2) {
                total = stat.totalBytes
                free = stat.availableBytes
            } else {
                @Suppress("DEPRECATION")
                total = stat.blockCount.toLong() * stat.blockSize.toLong()
                @Suppress("DEPRECATION")
                free = stat.availableBlocks.toLong() * stat.blockSize.toLong()
            }
            total to free
        } catch (e: Exception) {
            Log.w(TAG, "StatFs indisponível para $path: ${e.message}")
            null
        }
    }
}
