package dev.jjjarder.locusreader

import android.content.Intent
import dev.jjjarder.locusreader.diagnostics.LogBuffer
import dev.jjjarder.locusreader.session.CleanupSweep
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

/** D8/D11/D36/D64/D66: bridge registration and Android lifecycle forwarding. */
class MainActivity : FlutterActivity() {
    private var plugin: LocusPlugin? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        plugin = LocusPlugin.register(flutterEngine, this)
        LogBuffer.record("PICKER", "configureFlutterEngine plugin=$plugin")
        intent?.let { plugin?.handleIntent(it) }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        plugin?.handleIntent(intent)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        LogBuffer.record("PICKER", "onActivityResult rc=$requestCode res=$resultCode data=${data?.data} plugin=$plugin")
        if (plugin?.handleActivityResult(requestCode, resultCode, data) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        CleanupSweep.trim(applicationContext, activeSessionId = null)
    }

    override fun onDestroy() {
        plugin = null
        super.onDestroy()
    }
}
