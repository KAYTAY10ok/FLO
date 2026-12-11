package app.flo.music

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import org.json.JSONArray
import java.io.File

/**
 * Boîte d'envoi de FLŌ sur Android : ce qui est partagé à FLŌ (lien TikTok,
 * fichier) est gardé ici jusqu'à ce que l'app le lise par le canal
 * `flo/links`. Rien n'est perdu si l'app est fermée entre-temps.
 *
 * Chaque entrée est déjà un lien que l'app comprend :
 * - `flo://add?text=…&via=inbox` pour un texte partagé (on reste sur TikTok) ;
 * - `file:///…` pour un fichier reçu (copie dans le cache de l'app).
 */
object FloInbox {
    private const val PREFS = "flo_inbox"
    private const val KEY = "items"
    private const val MAX = 200

    @Synchronized
    fun add(context: Context, link: String) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val items = JSONArray(prefs.getString(KEY, "[]"))
        val kept = JSONArray()
        // Les plus anciennes sont abandonnées au-delà de MAX.
        val start = maxOf(0, items.length() - (MAX - 1))
        for (i in start until items.length()) kept.put(items.getString(i))
        kept.put(link)
        prefs.edit().putString(KEY, kept.toString()).commit()
    }

    @Synchronized
    fun take(context: Context): List<String> {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val items = JSONArray(prefs.getString(KEY, "[]"))
        prefs.edit().remove(KEY).commit()
        return (0 until items.length()).map { items.getString(it) }
    }

    /** Texte partagé → lien lu par l'app (caractères non réservés seulement). */
    fun textLink(text: String): String = "flo://add?text=" + Uri.encode(text) + "&via=inbox"

    /**
     * Copie un fichier reçu (content://) dans le cache de l'app et renvoie son
     * lien `file://`, ou null si illisible. À appeler hors du fil principal.
     */
    fun copyIn(context: Context, uri: Uri): String? {
        return try {
            var name = "fichier"
            context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) c.getString(0)?.let { name = it }
            }
            if (name == "fichier") uri.lastPathSegment?.let { name = it.substringAfterLast('/') }
            name = name.replace(Regex("[/\\\\:*?\"<>|]"), "_")
            val dir = File(context.cacheDir, "Recus").apply { mkdirs() }
            var dest = File(dir, name)
            var n = 2
            while (dest.exists()) {
                dest = File(dir, "${name.substringBeforeLast('.')} ($n).${name.substringAfterLast('.', "")}".trimEnd('.'))
                n++
            }
            context.contentResolver.openInputStream(uri)?.use { input ->
                dest.outputStream().use { input.copyTo(it) }
            } ?: return null
            Uri.fromFile(dest).toString()
        } catch (e: Exception) {
            null
        }
    }
}
