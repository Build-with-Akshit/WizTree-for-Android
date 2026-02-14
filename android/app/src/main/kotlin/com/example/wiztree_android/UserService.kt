package com.example.wiztree_android

import android.os.ParcelFileDescriptor
import android.util.Log
import java.io.BufferedWriter
import java.io.File
import java.io.OutputStreamWriter
import kotlin.system.exitProcess

class UserService : IUserService.Stub() {

    companion object {
        private const val TAG = "UserService"
        private val SKIP_PATHS = setOf("/proc", "/sys", "/dev", "/acct", "/sys/kernel")
    }

    override fun destroy() {
        exitProcess(0)
    }

    override fun executeCommand(
        command: Array<String>,
        env: Array<String>?,
        dir: String?,
        stdout: ParcelFileDescriptor,
        stderr: ParcelFileDescriptor
    ) {
        try {
            val pb = ProcessBuilder(*command)
            if (dir != null) {
                pb.directory(File(dir))
            }
            val process = pb.start()

            Thread {
                try {
                    ParcelFileDescriptor.AutoCloseOutputStream(stdout).use { outputStream ->
                        process.inputStream.copyTo(outputStream)
                    }
                } catch (e: Exception) {
                    Log.e(TAG, "Error copying stdout", e)
                }
            }.start()

            Thread {
                try {
                    ParcelFileDescriptor.AutoCloseOutputStream(stderr).use { errorStream ->
                        process.errorStream.copyTo(errorStream)
                    }
                } catch (e: Exception) {
                    Log.e(TAG, "Error copying stderr", e)
                }
            }.start()

        } catch (e: Exception) {
            Log.e(TAG, "Failed to start process", e)
            try { stdout.close() } catch (ignore: Exception) {}
            try { stderr.close() } catch (ignore: Exception) {}
        }
    }

    override fun scanFiles(rootPath: String, maxDepth: Int, resultOut: ParcelFileDescriptor) {
        Thread {
            try {
                ParcelFileDescriptor.AutoCloseOutputStream(resultOut).use { os ->
                    BufferedWriter(OutputStreamWriter(os)).use { writer ->
                        val root = File(rootPath)
                        if (root.exists()) {
                            scanDir(root, 0, maxDepth, writer)
                        }
                        writer.flush()
                    }
                }
                Log.d(TAG, "scanFiles completed for $rootPath")
            } catch (e: Exception) {
                Log.e(TAG, "scanFiles error", e)
                try { resultOut.close() } catch (ignore: Exception) {}
            }
        }.start()
    }

    private fun scanDir(dir: File, currentDepth: Int, maxDepth: Int, writer: BufferedWriter) {
        if (currentDepth > maxDepth) return

        val absPath = dir.absolutePath
        if (SKIP_PATHS.contains(absPath)) return

        try {
            // Write directory entry
            writer.write("D|0|$absPath")
            writer.newLine()

            val children = dir.listFiles() ?: return

            for (child in children) {
                try {
                    if (child.isDirectory) {
                        scanDir(child, currentDepth + 1, maxDepth, writer)
                    } else {
                        val size = child.length()
                        writer.write("F|$size|${child.absolutePath}")
                        writer.newLine()
                    }
                } catch (e: Exception) {
                    // Skip inaccessible files
                }
            }
        } catch (e: Exception) {
            // Skip inaccessible directories
        }
    }
}
