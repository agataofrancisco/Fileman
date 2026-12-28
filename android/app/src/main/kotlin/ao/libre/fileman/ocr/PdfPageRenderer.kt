package ao.libre.fileman.ocr

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import java.io.File
import java.io.FileNotFoundException

/**
 * Converte a primeira página de um PDF numa imagem temporária da cache privada.
 * Um PDF com palavra-passe lança SecurityException.
 */
object PdfPageRenderer {
    private const val WIDTH = 1240
    private const val MAX_HEIGHT = 3508

    fun renderFirstPage(context: Context, uri: Uri): File {
        val descriptor = context.contentResolver.openFileDescriptor(uri, "r")
            ?: throw FileNotFoundException("PDF inacessível")
        return descriptor.use { source ->
            PdfRenderer(source).use { renderer ->
                renderer.openPage(0).use { page ->
                    val height = (WIDTH.toLong() * page.height / page.width)
                        .coerceIn(1L, MAX_HEIGHT.toLong()).toInt()
                    val bitmap = Bitmap.createBitmap(WIDTH, height, Bitmap.Config.ARGB_8888)
                    try {
                        bitmap.eraseColor(Color.WHITE)
                        page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                        write(context, bitmap)
                    } finally {
                        bitmap.recycle()
                    }
                }
            }
        }
    }

    private fun write(context: Context, bitmap: Bitmap): File {
        val target = File.createTempFile("ocr_", ".tmp", context.cacheDir)
        try {
            target.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
            return target
        } catch (e: Exception) {
            target.delete()
            throw e
        }
    }
}
