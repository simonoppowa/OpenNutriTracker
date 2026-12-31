package com.opennutritracker.ont.opennutritracker

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import android.system.ErrnoException
import android.system.OsConstants
import androidx.activity.result.contract.ActivityResultContracts
import androidx.fragment.app.FragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.FileOutputStream
import java.io.IOException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * The folder the automatic export writes to (#1356), through the Storage
 * Access Framework: the user picks one folder in the system's picker and the
 * app keeps access to that folder alone, with no storage permission.
 *
 * Deliberately small steps (list, create, rename, delete) rather than one
 * "export" call: the order that keeps the last good file safe lives in Dart
 * (`AutoExportFileWriter`), where it is tested with every step failing.
 *
 * Files are addressed by exact name. Only names Dart asks about are ever
 * looked up, so no other file in the folder is reported or touched.
 */
class AutoExportFolderChannel(private val activity: FragmentActivity) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    // One step at a time: Dart stops waiting for a folder app that hangs, and
    // a step that still ends later may not run into the next export's.
    private val folderSteps = Dispatchers.IO.limitedParallelism(1)
    private var pendingPick: MethodChannel.Result? = null

    // Registered while the activity is constructed: the result API refuses a
    // registration once the activity has started.
    private val picker = activity.registerForActivityResult(OpenWritableTree()) { uri ->
        // Null when the process was recreated behind the picker: the Dart
        // side that asked is gone, so no access is taken and the user picks
        // again.
        val result = pendingPick ?: return@registerForActivityResult
        pendingPick = null
        if (uri == null) {
            result.success(null)
        } else {
            answer(result) { keepAccess(uri) }
        }
    }

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "pick" -> pick(result)
                "release" -> answer(result) { release(call.uri("folder")) }
                "list" -> answer(result) {
                    val names = call.argument<List<String>>("names").orEmpty()
                    children(openFolder(call.uri("folder")), names.toSet()).keys.toList()
                }
                "create" -> answer(result) {
                    create(
                        openFolder(call.uri("folder")),
                        call.argument<String>("name")!!,
                        call.argument<ByteArray>("bytes")!!,
                    )
                }
                "rename" -> answer(result) {
                    rename(
                        openFolder(call.uri("folder")),
                        call.argument<String>("from")!!,
                        call.argument<String>("to")!!,
                    )
                }
                "delete" -> answer(result) {
                    val name = call.argument<String>("name")!!
                    children(openFolder(call.uri("folder")), setOf(name))[name]?.let {
                        DocumentsContract.deleteDocument(resolver, it)
                    }
                    null
                }
                else -> result.notImplemented()
            }
        }
    }

    fun dispose() {
        scope.cancel()
        pendingPick = null
    }

    private val resolver get() = activity.applicationContext.contentResolver

    private fun pick(result: MethodChannel.Result) {
        if (pendingPick != null) {
            result.success(null)
            return
        }
        pendingPick = result
        try {
            picker.launch(null)
        } catch (e: Exception) {
            // No document picker on this device.
            pendingPick = null
            result.error(NO_PICKER, e.javaClass.simpleName, null)
        }
    }

    private fun keepAccess(tree: Uri): Map<String, String> {
        resolver.takePersistableUriPermission(tree, ACCESS)
        return mapOf("folder" to tree.toString(), "name" to displayName(rootOf(tree)).orEmpty())
    }

    private fun release(tree: Uri): Any? {
        try {
            resolver.releasePersistableUriPermission(tree, ACCESS)
        } catch (e: SecurityException) {
            // Already withdrawn in the system's settings.
        }
        return null
    }

    /** [tree], once the app may still write to it and it still exists. */
    private fun openFolder(tree: Uri): Uri {
        val granted = resolver.persistedUriPermissions.any {
            it.uri == tree && it.isWritePermission && it.isReadPermission
        }
        if (!granted) throw FolderException(ACCESS_LOST)
        if (displayName(rootOf(tree)) == null) throw FolderException(FOLDER_MISSING)
        return tree
    }

    private fun rootOf(tree: Uri): Uri = DocumentsContract.buildDocumentUriUsingTree(
        tree,
        DocumentsContract.getTreeDocumentId(tree),
    )

    private fun displayName(document: Uri): String? = try {
        resolver.query(document, arrayOf(Document.COLUMN_DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0) else null
        }
    } catch (e: IllegalArgumentException) {
        // How some providers answer for a document that is gone.
        null
    }

    private fun children(tree: Uri, names: Set<String>): Map<String, Uri> {
        val found = mutableMapOf<String, Uri>()
        val uri = DocumentsContract.buildChildDocumentsUriUsingTree(
            tree,
            DocumentsContract.getTreeDocumentId(tree),
        )
        val columns = arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME)
        // An unanswered query is not an empty folder: reading it as one would
        // start a second file next to the one that is there.
        val cursor = resolver.query(uri, columns, null, null, null)
            ?: throw FolderException(WRITE_FAILED)
        cursor.use {
            while (it.moveToNext()) {
                val name = it.getString(1)
                if (name in names) {
                    found[name] = DocumentsContract.buildDocumentUriUsingTree(tree, it.getString(0))
                }
            }
        }
        return found
    }

    private fun create(tree: Uri, name: String, bytes: ByteArray): Any? {
        // octet-stream, so that the provider does not append an extension.
        val file = DocumentsContract.createDocument(
            resolver,
            rootOf(tree),
            "application/octet-stream",
            name,
        ) ?: throw FolderException(WRITE_FAILED)
        try {
            requireReplaceable(file)
            val descriptor = resolver.openFileDescriptor(file, "w")
                ?: throw FolderException(WRITE_FAILED)
            descriptor.use {
                FileOutputStream(it.fileDescriptor).use { out ->
                    out.write(bytes)
                    out.flush()
                    try {
                        it.fileDescriptor.sync()
                    } catch (e: IOException) {
                        // A pipe or a proxy, which cannot be synced. A full
                        // disk is still a failure.
                        if (isStorageFull(e)) throw e
                    }
                }
            }
            if (displayName(file) != name || !holds(file, bytes.size)) {
                throw FolderException(WRITE_FAILED)
            }
        } catch (e: Exception) {
            // The document made a few lines up, so it is ours to remove.
            try {
                DocumentsContract.deleteDocument(resolver, file)
            } catch (_: Exception) {
                // Dart removes it by name before the next export.
            }
            throw e
        }
        return null
    }

    /** Reads the file back: a provider may report success for a short write. */
    private fun holds(file: Uri, size: Int): Boolean {
        val stream = resolver.openInputStream(file) ?: return false
        var total = 0L
        stream.use {
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val read = it.read(buffer)
                if (read < 0) break
                total += read
            }
        }
        return total == size.toLong()
    }

    /** Without renaming, a finished file cannot take the old one's place. */
    private fun requireReplaceable(file: Uri) {
        val needed = Document.FLAG_SUPPORTS_RENAME or Document.FLAG_SUPPORTS_DELETE
        val flags = resolver.query(file, arrayOf(Document.COLUMN_FLAGS), null, null, null)?.use {
            if (it.moveToFirst()) it.getInt(0) else 0
        } ?: 0
        if (flags and needed != needed) throw FolderException(UNSUPPORTED)
    }

    private fun rename(tree: Uri, from: String, to: String): Any? {
        val found = children(tree, setOf(from, to))
        val file = found[from] ?: throw FolderException(WRITE_FAILED)
        // A provider would pick a free name such as "export (1).zip".
        if (to in found) throw FolderException(WRITE_FAILED)
        val renamed = DocumentsContract.renameDocument(resolver, file, to) ?: file
        if (displayName(renamed) != to) throw FolderException(WRITE_FAILED)
        return null
    }

    private fun answer(result: MethodChannel.Result, work: () -> Any?) {
        scope.launch {
            try {
                result.success(withContext(folderSteps) { work() })
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                // The class name only: messages of the framework carry the
                // folder's path, which has no place in a log.
                result.error(codeFor(e), e.javaClass.simpleName, null)
            }
        }
    }

    private fun codeFor(error: Exception): String = when {
        error is FolderException -> error.code
        isStorageFull(error) -> STORAGE_FULL
        error is SecurityException -> ACCESS_LOST
        else -> WRITE_FAILED
    }

    private fun isStorageFull(error: Throwable): Boolean =
        generateSequence(error) { it.cause }.any {
            it is ErrnoException &&
                (it.errno == OsConstants.ENOSPC || it.errno == OsConstants.EDQUOT)
        }

    private fun MethodCall.uri(name: String): Uri = Uri.parse(argument<String>(name)!!)

    private class FolderException(val code: String) : Exception()

    private class OpenWritableTree : ActivityResultContracts.OpenDocumentTree() {
        override fun createIntent(context: Context, input: Uri?): Intent =
            super.createIntent(context, input)
                .addFlags(ACCESS or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
    }

    private companion object {
        const val CHANNEL = "com.opennutritracker/auto_export"
        const val ACCESS = Intent.FLAG_GRANT_READ_URI_PERMISSION or
            Intent.FLAG_GRANT_WRITE_URI_PERMISSION

        // Matched by AutoExportError in Dart.
        const val ACCESS_LOST = "access_lost"
        const val FOLDER_MISSING = "folder_missing"
        const val STORAGE_FULL = "storage_full"
        const val NO_PICKER = "no_folder_picker"
        const val UNSUPPORTED = "unsupported_folder"
        const val WRITE_FAILED = "write_failed"
    }
}
