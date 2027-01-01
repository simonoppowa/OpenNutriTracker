package com.opennutritracker.ont.opennutritracker

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.InputStream
import java.security.MessageDigest

/**
 * Holds the last file another app opened with OpenNutriTracker until Dart
 * takes it (#621).
 *
 * Dart takes the file only once the main screen exists, so one that arrives
 * during startup, onboarding or the storage recovery screen waits here. It
 * lives as long as the process; a copy left by an earlier one is deleted.
 *
 * The state is only touched on the main thread; the copy runs on IO.
 */
object OpenedFileInbox {
    /** The file comes from outside, so its size is not trusted. */
    private const val MAX_BYTES = 100L * 1024 * 1024
    private const val MAX_NAME_LENGTH = 255
    private const val DIRECTORY = "opened_files"

    private class OpenedFile(
        val name: String?,
        val copy: File?,
        val digest: String?,
        val problem: String?,
    )

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var latestRequest = 0
    private var pending: OpenedFile? = null
    private var listener: (() -> Unit)? = null

    /** Copies the current Dart side was given. It deletes them itself. */
    private val taken = mutableSetOf<File>()
    private var leftoversDeleted = false

    /**
     * Calls [onArrived] whenever a file is ready to be taken. A new engine
     * knows nothing of the files an earlier one took, so those go.
     */
    fun listen(onArrived: () -> Unit) {
        deleteTaken()
        listener = onArrived
    }

    /** Ends [listen], unless a newer engine is listening by now. */
    fun stopListening(onArrived: () -> Unit) {
        if (listener !== onArrived) return
        listener = null
        deleteTaken()
    }

    /**
     * Copies [uri] into the app's cache and calls [onCopied] when the granted
     * access is no longer needed. A newer request replaces an older one.
     */
    fun receive(context: Context, uri: Uri, onCopied: () -> Unit) {
        receive(context, onCopied) {
            copy(context, displayName(context, uri)) { context.contentResolver.openInputStream(uri) }
        }
    }

    /**
     * [receive] for [text] another app shared (#587). It goes the way of a
     * file, so it meets the same checks and the same dialog.
     */
    fun receiveText(context: Context, text: String, onCopied: () -> Unit) {
        receive(context, onCopied) { copy(context, null) { text.byteInputStream() } }
    }

    private fun receive(context: Context, onCopied: () -> Unit, copy: () -> OpenedFile) {
        deleteLeftovers(context)
        val request = ++latestRequest
        scope.launch {
            val file = withContext(Dispatchers.IO) { copy() }
            onCopied()
            if (request != latestRequest) {
                file.copy?.delete()
                return@launch
            }
            pending?.copy?.delete()
            pending = file
            listener?.invoke()
        }
    }

    /** The waiting file for the method channel, or null. Clears it. */
    fun take(): Map<String, String?>? {
        val file = pending ?: return null
        pending = null
        file.copy?.let(taken::add)
        return mapOf(
            "name" to file.name,
            "path" to file.copy?.path,
            "digest" to file.digest,
            "problem" to file.problem,
        )
    }

    /** Deletes copies of an earlier process. Does nothing after the first call. */
    fun deleteLeftovers(context: Context) {
        if (leftoversDeleted) return
        leftoversDeleted = true
        File(context.cacheDir, DIRECTORY).deleteRecursively()
    }

    private fun deleteTaken() {
        taken.forEach { it.delete() }
        taken.clear()
    }

    private fun copy(context: Context, name: String?, open: () -> InputStream?): OpenedFile {
        val digest = MessageDigest.getInstance("SHA-256")
        var target: File? = null
        val problem = try {
            val directory = File(context.cacheDir, DIRECTORY).apply { mkdirs() }
            // Never the name the other app gave: it may hold a path.
            target = File.createTempFile("opened", null, directory)
            copyLimited(open, target, digest)
        } catch (e: Exception) {
            // The access is gone, the provider failed, or the disk is full.
            "unreadable"
        }
        if (problem == null) {
            val hex = digest.digest().joinToString("") { "%02x".format(it) }
            return OpenedFile(name, target, hex, null)
        }
        target?.delete()
        return OpenedFile(name, null, null, problem)
    }

    /** Null when the content is fully in [target], else what is wrong with it. */
    private fun copyLimited(
        open: () -> InputStream?,
        target: File,
        digest: MessageDigest,
    ): String? {
        val input = open() ?: return "unreadable"
        var total = 0L
        input.use {
            target.outputStream().use { output ->
                val buffer = ByteArray(64 * 1024)
                while (true) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    total += count
                    if (total > MAX_BYTES) return "too_large"
                    output.write(buffer, 0, count)
                    digest.update(buffer, 0, count)
                }
            }
        }
        return if (total == 0L) "unreadable" else null
    }

    /** Shown to the user, never used as a path. */
    private fun displayName(context: Context, uri: Uri): String? =
        try {
            context.contentResolver
                .query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { if (it.moveToFirst()) it.getString(0)?.take(MAX_NAME_LENGTH) else null }
        } catch (e: Exception) {
            null
        }
}
