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
        val source: String,
        val name: String?,
        val copy: File?,
        val problem: String?,
    )

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var latestRequest = 0
    private var pending: OpenedFile? = null
    private var listener: (() -> Unit)? = null
    private var leftoversDeleted = false

    /** Calls [onArrived] whenever a file is ready to be taken. */
    fun listen(onArrived: () -> Unit) {
        listener = onArrived
    }

    /** Ends [listen], unless a newer engine is listening by now. */
    fun stopListening(onArrived: () -> Unit) {
        if (listener === onArrived) listener = null
    }

    /**
     * Copies [uri] into the app's cache and calls [onCopied] when the granted
     * access is no longer needed. A newer request replaces an older one.
     */
    fun receive(context: Context, uri: Uri, onCopied: () -> Unit) {
        deleteLeftovers(context)
        val request = ++latestRequest
        scope.launch {
            val file = withContext(Dispatchers.IO) { copy(context, uri) }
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
        return mapOf(
            "source" to file.source,
            "name" to file.name,
            "path" to file.copy?.path,
            "problem" to file.problem,
        )
    }

    /** Deletes copies of an earlier process. Does nothing after the first call. */
    fun deleteLeftovers(context: Context) {
        if (leftoversDeleted) return
        leftoversDeleted = true
        File(context.cacheDir, DIRECTORY).deleteRecursively()
    }

    private fun copy(context: Context, uri: Uri): OpenedFile {
        val source = uri.toString()
        val name = displayName(context, uri)
        var target: File? = null
        val problem = try {
            val directory = File(context.cacheDir, DIRECTORY).apply { mkdirs() }
            // Never the name the other app gave: it may hold a path.
            target = File.createTempFile("opened", null, directory)
            copyLimited(context, uri, target)
        } catch (e: Exception) {
            // The access is gone, the provider failed, or the disk is full.
            "unreadable"
        }
        if (problem == null) return OpenedFile(source, name, target, null)
        target?.delete()
        return OpenedFile(source, name, null, problem)
    }

    /** Null when [uri] is fully in [target], else what is wrong with it. */
    private fun copyLimited(context: Context, uri: Uri, target: File): String? {
        val input = context.contentResolver.openInputStream(uri) ?: return "unreadable"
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
