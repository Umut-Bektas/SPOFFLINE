package dev.spoffline.spoffline

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

class MainActivity : FlutterActivity() {
    private data class PendingInstall(
        val apkFile: File,
        val result: MethodChannel.Result,
    )

    private var pendingInstall: PendingInstall? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
