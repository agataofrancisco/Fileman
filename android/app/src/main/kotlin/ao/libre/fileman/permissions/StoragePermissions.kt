package ao.libre.fileman.permissions

import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat

/**
 * Verificação just-in-time de permissões de armazenamento.
 * Android 13+: READ_MEDIA_IMAGES/VIDEO/AUDIO.
 * Android < 13: READ_EXTERNAL_STORAGE.
 * Nunca solicita MANAGE_EXTERNAL_STORAGE por defeito.
 */
class StoragePermissions(private val activity: Activity, private val context: Context) {

    private val PERMISSIONS_API33 = arrayOf(
        android.Manifest.permission.READ_MEDIA_IMAGES,
        android.Manifest.permission.READ_MEDIA_VIDEO,
        android.Manifest.permission.READ_MEDIA_AUDIO
    )

    private val PERMISSIONS_API34 = arrayOf(
        android.Manifest.permission.READ_MEDIA_IMAGES,
        android.Manifest.permission.READ_MEDIA_VIDEO,
        android.Manifest.permission.READ_MEDIA_AUDIO,
        android.Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED
    )

    private val PERMISSIONS_LEGACY = arrayOf(
        android.Manifest.permission.READ_EXTERNAL_STORAGE
    )

    data class PermissionState(
        val granted: Boolean,
        val limited: Boolean,
        val denied: Boolean,
        val shouldShowRationale: Boolean,
        val apiLevel: Int
    )

    fun checkMediaPermissions(): PermissionState {
        val apiLevel = Build.VERSION.SDK_INT
        val permissions = when {
            apiLevel >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE -> PERMISSIONS_API34
            apiLevel >= Build.VERSION_CODES.TIRAMISU -> PERMISSIONS_API33
            else -> PERMISSIONS_LEGACY
        }

        var allGranted = true
        var anyDenied = false
        var shouldShowRationale = false

        for (perm in permissions) {
            val result = ContextCompat.checkSelfPermission(context, perm)
            if (result != PackageManager.PERMISSION_GRANTED) {
                allGranted = false
                anyDenied = true
                if (ActivityCompat.shouldShowRequestPermissionRationale(activity, perm)) {
                    shouldShowRationale = true
                }
            }
        }

        // Android 14+: acesso visual parcial (READ_MEDIA_VISUAL_USER_SELECTED).
        val visualSelectedGranted = apiLevel >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
            ContextCompat.checkSelfPermission(
                context,
                android.Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED
            ) == PackageManager.PERMISSION_GRANTED
        val limited = visualSelectedGranted && !allGranted

        return PermissionState(
            granted = allGranted,
            limited = limited,
            denied = anyDenied && !allGranted && !limited,
            shouldShowRationale = shouldShowRationale,
            apiLevel = apiLevel
        )
    }

    fun requestMediaPermissions(requestCode: Int) {
        val permissions = when {
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE -> PERMISSIONS_API34
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU -> PERMISSIONS_API33
            else -> PERMISSIONS_LEGACY
        }
        ActivityCompat.requestPermissions(activity, permissions, requestCode)
    }

    fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<String>,
        grantResults: IntArray
    ): PermissionState {
        var allGranted = true
        var anyDenied = false
        for (result in grantResults) {
            if (result != PackageManager.PERMISSION_GRANTED) {
                allGranted = false
                anyDenied = true
            }
        }
        return PermissionState(
            granted = allGranted,
            limited = false,
            denied = anyDenied && !allGranted,
            shouldShowRationale = false,
            apiLevel = Build.VERSION.SDK_INT
        )
    }

    fun isManageExternalStorageGranted(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return false
        return android.os.Environment.isExternalStorageManager()
    }

    fun openAllFilesAccessSettings() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        val intent = Intent(
            Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
            Uri.parse("package:${context.packageName}")
        )
        activity.startActivity(intent)
    }
}
