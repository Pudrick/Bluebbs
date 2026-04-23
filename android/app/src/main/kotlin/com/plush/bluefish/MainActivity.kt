package com.plush.bluefish

import android.Manifest
import android.content.ContentValues
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.io.IOException

class MainActivity : FlutterActivity() {
    companion object {
        private const val channelName = "bluefish/media_save"
        private const val saveMediaMethod = "saveMediaToGallery"
        private const val appAlbumName = "BlueFish"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            channelName,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                saveMediaMethod -> handleSaveMedia(call, result)
                else -> result.notImplemented()
            }
        }
    }

    private fun handleSaveMedia(call: MethodCall, result: MethodChannel.Result) {
        val mediaType = call.argument<String>("mediaType")
        val fileName = call.argument<String>("fileName")
        val mimeType = call.argument<String>("mimeType")
        val bytes = call.argument<ByteArray>("bytes")

        if (mediaType.isNullOrBlank() || fileName.isNullOrBlank() || mimeType.isNullOrBlank() || bytes == null) {
            result.error("invalid_arguments", "缺少必要的媒体保存参数。", null)
            return
        }

        try {
            val savedPath = saveMediaToGallery(
                mediaType = mediaType,
                fileName = fileName,
                mimeType = mimeType,
                bytes = bytes,
            )
            result.success(
                mapOf(
                    "path" to savedPath,
                    "fileName" to fileName,
                ),
            )
        } catch (error: SecurityException) {
            result.error(
                "permission_denied",
                error.message ?: "当前系统版本需要授予存储权限后才能保存媒体。",
                null,
            )
        } catch (error: IllegalArgumentException) {
            result.error("invalid_arguments", error.message, null)
        } catch (error: IOException) {
            result.error("save_failed", error.message, null)
        }
    }

    @Throws(IOException::class)
    private fun saveMediaToGallery(
        mediaType: String,
        fileName: String,
        mimeType: String,
        bytes: ByteArray,
    ): String {
        val collectionUri = when (mediaType) {
            "image" -> MediaStore.Images.Media.EXTERNAL_CONTENT_URI
            "video" -> MediaStore.Video.Media.EXTERNAL_CONTENT_URI
            else -> throw IllegalArgumentException("不支持的媒体类型：$mediaType")
        }
        val baseDirectory = when (mediaType) {
            "image" -> Environment.DIRECTORY_PICTURES
            "video" -> Environment.DIRECTORY_MOVIES
            else -> throw IllegalArgumentException("不支持的媒体类型：$mediaType")
        }
        val relativeDirectory = "$baseDirectory/$appAlbumName"

        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            saveWithMediaStore(
                collectionUri = collectionUri,
                relativeDirectory = relativeDirectory,
                fileName = fileName,
                mimeType = mimeType,
                bytes = bytes,
            )
        } else {
            saveToLegacyPublicDirectory(
                baseDirectory = baseDirectory,
                fileName = fileName,
                mimeType = mimeType,
                bytes = bytes,
            )
        }
    }

    @Throws(IOException::class)
    private fun saveWithMediaStore(
        collectionUri: android.net.Uri,
        relativeDirectory: String,
        fileName: String,
        mimeType: String,
        bytes: ByteArray,
    ): String {
        val resolver = applicationContext.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
            put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
            put(MediaStore.MediaColumns.RELATIVE_PATH, relativeDirectory)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }

        val itemUri = resolver.insert(collectionUri, values)
            ?: throw IOException("无法创建系统媒体库条目。")

        try {
            resolver.openOutputStream(itemUri)?.use { output ->
                output.write(bytes)
                output.flush()
            } ?: throw IOException("无法打开系统媒体库输出流。")

            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(itemUri, values, null, null)
        } catch (error: Exception) {
            resolver.delete(itemUri, null, null)
            throw IOException(error.message ?: "写入系统媒体库失败。", error)
        }

        return "$relativeDirectory/$fileName"
    }

    @Suppress("DEPRECATION")
    @Throws(IOException::class, SecurityException::class)
    private fun saveToLegacyPublicDirectory(
        baseDirectory: String,
        fileName: String,
        mimeType: String,
        bytes: ByteArray,
    ): String {
        val permissionState = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.WRITE_EXTERNAL_STORAGE,
        )
        if (permissionState != android.content.pm.PackageManager.PERMISSION_GRANTED) {
            throw SecurityException("旧版 Android 需要授予存储权限后才能保存媒体。")
        }

        val publicDirectory = Environment.getExternalStoragePublicDirectory(baseDirectory)
            ?: throw IOException("无法访问系统公共媒体目录。")
        val appDirectory = File(publicDirectory, appAlbumName)
        if (!appDirectory.exists() && !appDirectory.mkdirs()) {
            throw IOException("无法创建系统公共媒体目录。")
        }

        val destinationFile = resolveUniqueFile(appDirectory, fileName)
        FileOutputStream(destinationFile).use { output ->
            output.write(bytes)
            output.flush()
        }

        MediaScannerConnection.scanFile(
            applicationContext,
            arrayOf(destinationFile.absolutePath),
            arrayOf(mimeType),
            null,
        )

        return "$baseDirectory/$appAlbumName/${destinationFile.name}"
    }

    private fun resolveUniqueFile(directory: File, fileName: String): File {
        val extensionIndex = fileName.lastIndexOf('.')
        val hasExtension = extensionIndex > 0 && extensionIndex < fileName.length - 1
        val extension = if (hasExtension) fileName.substring(extensionIndex) else ""
        val baseName = if (hasExtension) fileName.substring(0, extensionIndex) else fileName

        var candidate = File(directory, fileName)
        var suffix = 1
        while (candidate.exists()) {
            candidate = File(directory, "${baseName}_$suffix$extension")
            suffix += 1
        }
        return candidate
    }
}
