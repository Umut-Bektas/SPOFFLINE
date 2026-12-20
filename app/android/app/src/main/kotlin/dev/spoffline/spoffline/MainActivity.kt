package dev.spoffline.spoffline

import android.content.ActivityNotFoundException
import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.provider.DocumentsContract
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private data class PendingInstall(
        val apkFile: File,
        val result: MethodChannel.Result,
    )

    private var pendingInstall: PendingInstall? = null
    private val folderImportExecutor = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "dev.spoffline/library",
        )
            .setMethodCallHandler { call, result ->
                if (call.method != "importFolder") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }

                val treeUri = call.argument<String>("treeUri")?.let(Uri::parse)
                val destinationPath = call.argument<String>("destinationPath")
                val existingSourceUris =
                    call.argument<List<String>>("existingSourceUris")?.toSet()
                        ?: emptySet()
                if (treeUri == null || destinationPath == null) {
                    result.error(
                        "INVALID_FOLDER_REQUEST",
                        "The selected folder or destination is missing.",
                        null,
                    )
                    return@setMethodCallHandler
                }

                folderImportExecutor.execute {
                    try {
                        val imported = copySafFolder(
                            treeUri,
                            destinationPath,
                            existingSourceUris,
                        )
                        runOnUiThread { result.success(imported) }
                    } catch (error: IOException) {
                        runOnUiThread {
                            result.error(
                                "FOLDER_IMPORT_FAILED",
                                error.message ?: "The folder could not be imported.",
                                null,
                            )
                        }
                    } catch (error: SecurityException) {
                        runOnUiThread {
                            result.error(
                                "FOLDER_PERMISSION_DENIED",
                                error.message ?: "Access to the selected folder was denied.",
                                null,
                            )
                        }
                    } catch (error: IllegalArgumentException) {
                        runOnUiThread {
                            result.error(
                                "INVALID_FOLDER",
                                error.message ?: "The selected folder is invalid.",
                                null,
                            )
                        }
                    } catch (error: RuntimeException) {
                        runOnUiThread {
                            result.error(
                                "FOLDER_IMPORT_FAILED",
                                error.message ?: "The folder could not be imported.",
                                null,
                            )
                        }
                    }
                }
            }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "dev.spoffline/update",
        )
            .setMethodCallHandler { call, result ->
                if (call.method != "installApk") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }

                val path = call.argument<String>("path")
                if (path == null) {
                    result.error("INVALID_APK_PATH", "APK path is missing.", null)
                    return@setMethodCallHandler
                }

                try {
                    val updateDirectory = File(cacheDir, "spoffline-update").canonicalFile
                    val apkFile = File(path).canonicalFile
                    if (
                        !apkFile.path.startsWith(
                            updateDirectory.path + File.separator,
                        ) ||
                        !apkFile.isFile ||
                        apkFile.extension != "apk"
                    ) {
                        result.error(
                            "INVALID_APK_PATH",
                            "The APK is not in the update cache.",
                            null,
                        )
                        return@setMethodCallHandler
                    }

                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                        !packageManager.canRequestPackageInstalls()
                    ) {
                        pendingInstall = PendingInstall(apkFile, result)
                        startActivityForResult(
                            Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName"),
                            ),
                            INSTALL_PERMISSION_REQUEST,
                        )
                    } else {
                        launchPackageInstaller(apkFile, result)
                    }
                } catch (error: ActivityNotFoundException) {
                    pendingInstall = null
                    result.error(
                        "INSTALLER_UNAVAILABLE",
                        error.message ?: "No Android package installer is available.",
                        null,
                    )
                } catch (error: IllegalArgumentException) {
                    pendingInstall = null
                    result.error(
                        "INVALID_APK",
                        error.message ?: "The downloaded APK is invalid.",
                        null,
                    )
                } catch (error: SecurityException) {
                    pendingInstall = null
                    result.error(
                        "INSTALL_PERMISSION_REQUIRED",
                        error.message ?: "Android blocked APK installation.",
                        null,
                    )
                } catch (error: IOException) {
                    pendingInstall = null
                    result.error(
                        "APK_ACCESS_FAILED",
                        error.message ?: "The downloaded APK could not be accessed.",
                        null,
                    )
                }
            }
    }

    private fun copySafFolder(
        treeUri: Uri,
        destinationPath: String,
        existingSourceUris: Set<String>,
    ): Map<String, Any> {
        if (treeUri.scheme != "content") {
            throw IllegalArgumentException("The selected folder URI is invalid.")
        }
        val destination = File(destinationPath).canonicalFile
        val appFiles = filesDir.canonicalFile
        if (
            !destination.path.startsWith(appFiles.path + File.separator) ||
            (!destination.exists() && !destination.mkdirs())
        ) {
            throw IOException("The app media folder could not be created.")
        }

        val copiedFiles = mutableListOf<File>()
        val importedFiles = mutableListOf<Map<String, String>>()
        try {
            val rootDocumentId = DocumentsContract.getTreeDocumentId(treeUri)
            val rootDocumentUri =
                DocumentsContract.buildDocumentUriUsingTree(treeUri, rootDocumentId)
            val folderName = queryDisplayName(rootDocumentUri) ?: "Imported folder"
            val seenUris = existingSourceUris.toMutableSet()
            copySafChildren(
                treeUri,
                rootDocumentId,
                destination,
                seenUris,
                copiedFiles,
                importedFiles,
            )
            return mapOf(
                "folderName" to folderName,
                "files" to importedFiles,
            )
        } catch (error: IOException) {
            copiedFiles.forEach { it.delete() }
            throw error
        } catch (error: SecurityException) {
            copiedFiles.forEach { it.delete() }
            throw error
        } catch (error: IllegalArgumentException) {
            copiedFiles.forEach { it.delete() }
            throw error
        } catch (error: RuntimeException) {
            copiedFiles.forEach { it.delete() }
            throw error
        }
    }

    private fun copySafChildren(
        treeUri: Uri,
        parentDocumentId: String,
        destination: File,
        seenUris: MutableSet<String>,
        copiedFiles: MutableList<File>,
        importedFiles: MutableList<Map<String, String>>,
    ) {
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(
            treeUri,
            parentDocumentId,
        )
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
        )
        val cursor = contentResolver.query(
            childrenUri,
            projection,
            null,
            null,
            null,
        ) ?: throw IOException("The selected folder could not be read.")

        cursor.use { documents ->
            val idColumn = documents.getColumnIndexOrThrow(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            )
            val nameColumn = documents.getColumnIndexOrThrow(
                DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            )
            val mimeColumn = documents.getColumnIndexOrThrow(
                DocumentsContract.Document.COLUMN_MIME_TYPE,
            )
            while (documents.moveToNext()) {
                val documentId = documents.getString(idColumn)
                val displayName = documents.getString(nameColumn) ?: ""
                val mimeType = documents.getString(mimeColumn)
                if (mimeType == DocumentsContract.Document.MIME_TYPE_DIR) {
                    copySafChildren(
                        treeUri,
                        documentId,
                        destination,
                        seenUris,
                        copiedFiles,
                        importedFiles,
                    )
                    continue
                }

                val extension = displayName.substringAfterLast('.', "")
                    .lowercase()
                if (extension != "mp3" && extension != "mp4") continue

                val documentUri =
                    DocumentsContract.buildDocumentUriUsingTree(treeUri, documentId)
                val sourceUri = documentUri.toString()
                if (!seenUris.add(sourceUri)) continue

                val safeName = displayName
                    .replace("/", "_")
                    .replace("\\", "_")
                    .ifBlank { "media.$extension" }
                val output = File(
                    destination,
                    "${UUID.randomUUID()}_$safeName",
                )
                copiedFiles.add(output)
                val inputStream = contentResolver.openInputStream(documentUri)
                    ?: throw IOException("Could not read $displayName.")
                inputStream.use { input ->
                    output.outputStream().buffered().use { target ->
                        input.copyTo(target, 64 * 1024)
                    }
                }
                importedFiles.add(
                    mapOf(
                        "sourceUri" to sourceUri,
                        "path" to output.canonicalPath,
                        "title" to displayName
                            .substringBeforeLast('.', displayName)
                            .ifBlank { "media" },
                    ),
                )
            }
        }
    }

    private fun queryDisplayName(documentUri: Uri): String? {
        val projection = arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
        val cursor: Cursor = contentResolver.query(
            documentUri,
            projection,
            null,
            null,
            null,
        ) ?: return null
        cursor.use {
            if (!it.moveToFirst()) return null
            return it.getString(
                it.getColumnIndexOrThrow(
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                ),
            )
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != INSTALL_PERMISSION_REQUEST) return

        val pending = pendingInstall ?: return
        pendingInstall = null
        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.canRequestPackageInstalls()
        ) {
            launchPackageInstaller(pending.apkFile, pending.result)
        } else {
            pending.result.error(
                "INSTALL_PERMISSION_REQUIRED",
                "Allow installs from spoffline in Android settings to continue.",
                null,
            )
        }
    }

    private fun launchPackageInstaller(
        apkFile: File,
        result: MethodChannel.Result,
    ) {
        try {
            val apkUri = FileProvider.getUriForFile(
                this,
                "$packageName.updates",
                apkFile,
            )
            val installIntent = Intent(Intent.ACTION_INSTALL_PACKAGE).apply {
                setDataAndType(
                    apkUri,
                    "application/vnd.android.package-archive",
                )
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(installIntent)
            result.success(null)
        } catch (error: ActivityNotFoundException) {
            result.error(
                "INSTALLER_UNAVAILABLE",
                error.message ?: "No Android package installer is available.",
                null,
            )
        } catch (error: IllegalArgumentException) {
            result.error(
                "INVALID_APK",
                error.message ?: "The downloaded APK is invalid.",
                null,
            )
        } catch (error: SecurityException) {
            result.error(
                "INSTALL_PERMISSION_REQUIRED",
                error.message ?: "Android blocked APK installation.",
                null,
            )
        }
    }

    companion object {
        private const val INSTALL_PERMISSION_REQUEST = 4142
    }
}
