package app.flo.music

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.widget.Toast

/**
 * « Partager › FLŌ » depuis TikTok (ou YouTube, le navigateur…) : écran
 * invisible. Le lien est déposé dans la boîte de FLŌ, un message confirme
 * l'envoi, et on reste sur TikTok. FLŌ (démarré sans s'afficher s'il était
 * fermé) ajoute le son en arrière-plan et prévient par une notification.
 *
 * Les fichiers partagés (export TikTok, musique) vont à [MainActivity],
 * qui s'ouvre pour les importer.
 */
class ShareActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val text = listOfNotNull(
            intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString(),
            intent.getStringExtra(Intent.EXTRA_SUBJECT),
        ).firstOrNull { it.contains("http") } ?: intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
        if (text.isNullOrBlank()) {
            Toast.makeText(this, "Aucun lien à envoyer à FLŌ", Toast.LENGTH_SHORT).show()
            finish()
            return
        }
        FloInbox.add(applicationContext, FloInbox.textLink(text.trim()))
        Toast.makeText(this, "Envoyé à FLŌ ✓", Toast.LENGTH_SHORT).show()
        // FLŌ démarre (sans s'afficher) s'il était fermé, puis lit la boîte.
        try {
            FloEngine.get(applicationContext)
        } catch (e: Exception) {
            // Le lien reste dans la boîte : ajouté à la prochaine ouverture.
        }
        FloLinksPlugin.signal()
        finish()
    }

    companion object {
        /** Fichiers joints à un partage (EXTRA_STREAM). */
        fun streams(intent: Intent?): List<Uri> {
            if (intent == null) return emptyList()
            return when (intent.action) {
                Intent.ACTION_SEND -> listOfNotNull(
                    if (Build.VERSION.SDK_INT >= 33) intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                    else @Suppress("DEPRECATION") intent.getParcelableExtra(Intent.EXTRA_STREAM),
                )
                Intent.ACTION_SEND_MULTIPLE ->
                    (if (Build.VERSION.SDK_INT >= 33) intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
                    else @Suppress("DEPRECATION") intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)) ?: emptyList()
                else -> emptyList()
            }
        }
    }
}
