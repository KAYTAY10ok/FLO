package app.flo.music

import android.content.Context
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.embedding.engine.FlutterEngine

/**
 * Le moteur Flutter de FLŌ, partagé entre l'écran principal, la lecture en
 * arrière-plan (audio_service) et le partage : un lien partagé depuis TikTok
 * démarre FLŌ sans l'afficher, qui ajoute le son en arrière-plan.
 */
object FloEngine {
    fun get(context: Context): FlutterEngine {
        val engine = AudioServicePlugin.getFlutterEngine(context.applicationContext)
        attach(engine)
        return engine
    }

    /** Canaux propres à FLŌ (liens reçus, système), une seule fois par moteur. */
    fun attach(engine: FlutterEngine) {
        if (!engine.plugins.has(FloLinksPlugin::class.java)) engine.plugins.add(FloLinksPlugin())
        if (!engine.plugins.has(FloSystemPlugin::class.java)) engine.plugins.add(FloSystemPlugin())
    }
}
