package ao.libre.fileman.storage

import android.content.ContentResolver
import android.net.Uri
import android.util.Log
import java.security.MessageDigest

/**
 * Cálculo de hash criptográfico por streaming sobre ContentResolver.
 *
 * Usado para validar duplicados exatos. Nunca carrega o ficheiro inteiro em
 * memória e suporta hashing parcial (primeiros N bytes) para pré-filtragem.
 */
object FileHasher {

    private const val TAG = "FileHasher"
    private const val BUFFER_SIZE = 64 * 1024

    data class HashResult(
        val hash: String,
        val bytesRead: Long,
        val truncated: Boolean,
        val error: String? = null
    )

    /**
     * @param maxBytes 0 para hash completo; >0 para hashing parcial.
     */
    fun hash(
        resolver: ContentResolver,
        uri: Uri,
        maxBytes: Long = 0L,
        algorithm: String = "SHA-256"
    ): HashResult {
        return try {
            val digest = MessageDigest.getInstance(algorithm)
            val limit = if (maxBytes > 0L) maxBytes else Long.MAX_VALUE
            var total = 0L
            var truncated = false

            val input = resolver.openInputStream(uri)
                ?: return HashResult("", 0L, false, "Não foi possível abrir o ficheiro")

            input.use { stream ->
                val buffer = ByteArray(BUFFER_SIZE)
                while (total < limit) {
                    val remaining = limit - total
                    val toRead = if (remaining < buffer.size) remaining.toInt() else buffer.size
                    if (toRead <= 0) break
                    val read = stream.read(buffer, 0, toRead)
                    if (read <= 0) break
                    digest.update(buffer, 0, read)
                    total += read
                }

                // Distinguir "ficheiro com exatamente maxBytes" de "ficheiro maior".
                if (maxBytes > 0L && total >= maxBytes) {
                    truncated = stream.read() != -1
                }
            }

            val hex = digest.digest().joinToString("") { byte ->
                "%02x".format(byte)
            }
            HashResult(hex, total, truncated, null)
        } catch (e: Exception) {
            Log.e(TAG, "Falha ao calcular hash de $uri", e)
            HashResult("", 0L, false, e.message ?: e.toString())
        }
    }
}
