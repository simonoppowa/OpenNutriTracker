package com.opennutritracker.ont.opennutritracker

import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.os.Bundle

/**
 * Receives a file another app opens with OpenNutriTracker ("Open with"), hands
 * it to [OpenedFileInbox] and brings the app to the front (#621).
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
        val uri = intent.data
        // A recreated activity or one restored from Recents carries the old
        // intent: that file was already handled.
        val isRepeat = savedInstanceState != null ||
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (isRepeat || intent.action != Intent.ACTION_VIEW || uri == null || !isForeignContent(uri)) {
            finish()
            return
        }

        OpenedFileInbox.receive(applicationContext, uri) { finish() }
        startActivity(
            Intent.makeMainActivity(ComponentName(this, MainActivity::class.java))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED),
        )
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
