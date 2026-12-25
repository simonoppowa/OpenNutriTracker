package com.opennutritracker.ont.opennutritracker

import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.os.Bundle

/**
 * Takes a tap on a widget button, remembers it for Dart and brings the app
 * to the front (#832). Shows nothing itself.
 *
 * An activity of its own, not an extra on [MainActivity]'s intent, for two
 * reasons. [MainActivity] is exported, so any app could send it that extra;
 * this one is not. And Android keeps the intent an activity was started
 * with and hands it out again after a rotation, a restore or a return from
 * Recents, which would repeat the tap. Kept in memory, it is gone once read.
 */
class QuickActionActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) pending = QuickAction.of(intent?.action)
        // What the launcher icon sends, so that a later tap on the icon finds
        // this task. CLEAR_TOP closes a photo picker or purchase screen on
        // top of the app and SINGLE_TOP keeps the running MainActivity below
        // it: a second one would open the same database twice.
        startActivity(
            Intent.makeMainActivity(ComponentName(this, MainActivity::class.java))
                .addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP,
                ),
        )
        finish()
    }

    companion object {
        private var pending: QuickAction? = null

        /** The tap Dart has not seen yet, once. Main thread only, like
         * [onCreate] and the method channel. */
        fun takePending(): QuickAction? = pending.also { pending = null }
    }
}
