package tech.loable.coinbree

import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// local_auth needs a FragmentActivity for the system unlock prompt.
class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        // Before the first frame: the app switcher shows no content and
        // screenshots are refused.
        window.setFlags(
            WindowManager.LayoutParams.FLAG_SECURE,
            WindowManager.LayoutParams.FLAG_SECURE,
        )
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Only a debug build started with invented demo data asks for this
        // (lib/security/screen_capture.dart), for the store screenshots. A
        // release build never clears the flag, whatever it is asked.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "tech.loable.coinbree/screen",
        ).setMethodCallHandler { call, result ->
            if (call.method == "allowCapture" && BuildConfig.DEBUG) {
                runOnUiThread {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                }
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
    }
}
