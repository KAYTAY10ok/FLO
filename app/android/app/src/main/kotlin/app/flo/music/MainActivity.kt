package app.flo.music

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine

/**
 * Écran principal. Moteur partagé avec la lecture en arrière-plan et le
 * partage ([FloEngine]) ; reçoit aussi les fichiers « Ouvrir avec FLŌ »
 * (export TikTok, sauvegarde, musique).
 */
class MainActivity : AudioServiceActivity() {
    override fun provideFlutterEngine(context: Context): FlutterEngine = FloEngine.get(context)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        FloEngine.attach(flutterEngine)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) receive(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        receive(intent)
    }

    private fun receive(intent: Intent?) {
        val uris = mutableListOf<Uri>()
        when (intent?.action) {
            Intent.ACTION_VIEW -> intent.data?.let { if (it.scheme == "content" || it.scheme == "file") uris.add(it) }
            Intent.ACTION_SEND, Intent.ACTION_SEND_MULTIPLE -> uris.addAll(ShareActivity.streams(intent))
        }
        if (uris.isEmpty()) return
        val app = applicationContext
        // Copie hors du fil principal (un export TikTok peut peser lourd).
        Thread {
            for (u in uris) FloInbox.copyIn(app, u)?.let { FloInbox.add(app, it) }
            FloLinksPlugin.signal()
        }.start()
    }
}
