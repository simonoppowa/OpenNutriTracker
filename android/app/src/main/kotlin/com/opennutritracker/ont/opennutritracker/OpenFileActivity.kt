package com.opennutritracker.ont.opennutritracker

import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.core.content.IntentCompat

/**
 * Receives a file another app opens with OpenNutriTracker ("Open with"), or a
 * file or text it shares (#587), hands it to [OpenedFileInbox] and brings the
 * app to the front (#621).
 *
 * An activity of its own rather than an intent filter on [MainActivity],
 * because a file manager usually starts the target inside its own task. There
 * `singleTop` does not find the running [MainActivity] and Android would
 * create a second one, with a second Flutter engine on the same Hive files.
 * From here the app is started exactly the way the launcher icon starts it,
 * which reuses the running activity and leaves whatever is open in it alone.
 *
 * It shows nothing, and stays until the copy is finished because the read
 * access Android granted belongs to this activity.
 */
class OpenFileActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // A recreated activity or one restored from Recents carries the old
        // intent: that file was already handled.
        val isRepeat = savedInstanceState != null ||
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (isRepeat || !receive()) {
            finish()
            return
        }

        startActivity(
            Intent.makeMainActivity(ComponentName(this, MainActivity::class.java))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED),
        )
    }

    /** Hands what the intent brings to the inbox. False when it brings nothing. */
    private fun receive(): Boolean {
        val uri = when (intent.action) {
            Intent.ACTION_VIEW -> intent.data
            Intent.ACTION_SEND -> sharedFile()
            else -> null
        }
        if (uri != null) {
            if (!isForeignContent(uri)) return false
            OpenedFileInbox.receive(applicationContext, uri) { finish() }
            return true
        }
        if (intent.action != Intent.ACTION_SEND) return false
        val text = sharedText() ?: return false
        OpenedFileInbox.receiveText(applicationContext, text) { finish() }
        return true
    }

    private fun sharedFile(): Uri? =
        try {
            IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java)
        } catch (e: RuntimeException) {
            // Extras another app put together may not unpack here.
            null
        }

    /** A CharSequence: some apps share styled text, which is not a String. */
    private fun sharedText(): String? =
        try {
            intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()?.takeIf { it.isNotBlank() }
        } catch (e: RuntimeException) {
            null
        }

    /**
     * Only `content://`, and not from a provider of this app: those are
     * readable here without any grant, so another app could name a file in
     * them that it has no access to itself.
     */
    private fun isForeignContent(uri: Uri): Boolean {
        if (uri.scheme != "content") return false
        val authority = uri.authority?.substringAfterLast('@') ?: return false
        return packageManager.resolveContentProvider(authority, 0)?.packageName != packageName
    }
}
