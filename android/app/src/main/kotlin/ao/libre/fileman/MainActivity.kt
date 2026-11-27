package ao.libre.fileman

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import androidx.annotation.NonNull
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import ao.libre.fileman.bridge.StorageBridge

class MainActivity : FlutterActivity() {

    private lateinit var storageBridge: StorageBridge

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        storageBridge = StorageBridge.registerWith(flutterEngine.dartExecutor.binaryMessenger, this)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
    }

    /** Encaminhar onActivityResult para o bridge (trash/delete confirmations). */
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (::storageBridge.isInitialized) {
            storageBridge.onActivityResult(requestCode, resultCode, data)
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    /** Encaminhar resultado de permissões para o bridge. */
    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        if (::storageBridge.isInitialized) {
            storageBridge.onRequestPermissionsResult(requestCode, permissions, grantResults)
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }
}
