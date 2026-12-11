package com.nullpeer.app

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import java.io.File
import java.security.MessageDigest

object PatchLoader {
    private const val TAG = "NullPeerUpdate"
    private const val DIRECTORY = "patches"
    private const val ACTIVE = "active"
    private const val ATTEMPTS = "boot_attempts"
    private const val REJECTED = "rejected"
    private const val MAX_ATTEMPTS = 2

    fun directory(context: Context): File = File(context.filesDir, DIRECTORY)

    private fun installedVersion(context: Context): Pair<String, Long> {
        val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.packageManager.getPackageInfo(context.packageName, PackageManager.PackageInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            context.packageManager.getPackageInfo(context.packageName, 0)
        }
        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) info.longVersionCode else {
            @Suppress("DEPRECATION")
            info.versionCode.toLong()
        }
        return (info.versionName ?: "") to releaseBuild(code)
    }

    fun releaseBuild(code: Long): Long = if (code >= 1000) code % 1000 else code

    private fun sha256(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(1 shl 16)
            while (true) {
                val read = input.read(buffer)
                if (read < 0) break
                digest.update(buffer, 0, read)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    fun clear(context: Context) {
        directory(context).deleteRecursively()
    }

    fun activeLibrary(context: Context): String? {
        val root = directory(context)
        val manifestFile = File(root, ACTIVE)
        if (!manifestFile.isFile) return null
        return try {
            val manifest = manifestFile.readLines().mapNotNull { line ->
                line.split('=', limit = 2).takeIf { it.size == 2 }?.let { it[0].trim() to it[1].trim() }
            }.toMap()
            val (version, build) = installedVersion(context)
            val library = File(root, manifest["file"] ?: return null).canonicalFile
            val valid = manifest["version"] == "$version+$build" &&
                library.parentFile?.canonicalPath == root.canonicalPath &&
                library.isFile &&
                sha256(library) == manifest["sha256"]
            if (!valid) {
                Log.w(TAG, "Discarding patch that does not match this installation")
                clear(context)
                return null
            }
            val attemptsFile = File(root, ATTEMPTS)
            val attempts = attemptsFile.takeIf { it.isFile }?.readText()?.trim()?.toIntOrNull() ?: 0
            if (attempts >= MAX_ATTEMPTS) {
                Log.w(TAG, "Rolling back patch after failed starts")
                clear(context)
                root.mkdirs()
                File(root, REJECTED).writeText(manifest["sha256"] ?: "")
                return null
            }
            attemptsFile.writeText((attempts + 1).toString())
            Log.i(TAG, "Starting with patch ${manifest["patch"]} (${manifest["sha256"]})")
            library.path
        } catch (error: Exception) {
            Log.w(TAG, "Discarding unreadable patch", error)
            clear(context)
            null
        }
    }

    fun markHealthy(context: Context) {
        File(directory(context), ATTEMPTS).delete()
    }
}
