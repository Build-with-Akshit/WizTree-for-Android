package com.example.wiztree_android

import android.os.ParcelFileDescriptor
import android.util.Log
import java.io.BufferedOutputStream
import java.io.DataOutputStream
import java.io.File
import java.io.IOException
import java.nio.file.FileVisitOption
import java.nio.file.FileVisitResult
import java.nio.file.Files
import java.nio.file.Path
import java.nio.file.Paths
import java.nio.file.SimpleFileVisitor
import java.nio.file.attribute.BasicFileAttributes
import kotlin.system.exitProcess

class UserService : IUserService.Stub() {

    companion object {
        private const val TAG = "UserService"
        private val SKIP_PATHS = setOf("/proc", "/sys", "/dev", "/acct", "/sys/kernel")
        private const val BUFFER_SIZE = 8192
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
            if (dir != null) pb.directory(File(dir))
            val process = pb.start()

            Thread {
                try {
                    ParcelFileDescriptor.AutoCloseOutputStream(stdout).use { os ->
                        process.inputStream.copyTo(os)
                    }
                } catch (e: Exception) {
                    Log.e(TAG, "Error copying stdout", e)
                }
            }.start()

            Thread {
                try {
                    ParcelFileDescriptor.AutoCloseOutputStream(stderr).use { es ->
                        process.errorStream.copyTo(es)
                    }
                } catch (e: Exception) {
                    Log.e(TAG, "Error copying stderr", e)
                }
            }.start()
        } catch (e: Exception) {
            Log.e(TAG, "Failed to start process", e)
            try { stdout.close() } catch (_: Exception) {}
            try { stderr.close() } catch (_: Exception) {}
        }
    }

    override fun scanFiles(rootPath: String, maxDepth: Int, resultOut: ParcelFileDescriptor) {
        Thread {
            var count = 0
            try {
                val dos = DataOutputStream(
                    BufferedOutputStream(
                        ParcelFileDescriptor.AutoCloseOutputStream(resultOut),
                        BUFFER_SIZE
                    )
                )

                val rootDir = Paths.get(rootPath)
                if (!Files.exists(rootDir)) {
                    dos.close()
                    return@Thread
                }

                Files.walkFileTree(
                    rootDir,
                    emptySet<FileVisitOption>(),
                    maxDepth,
                    object : SimpleFileVisitor<Path>() {

                        override fun preVisitDirectory(
                            dir: Path,
                            attrs: BasicFileAttributes
                        ): FileVisitResult {
                            val absPath = dir.toString()
                            if (SKIP_PATHS.contains(absPath)) {
                                return FileVisitResult.SKIP_SUBTREE
                            }
                            writeEntry(dos, 0, 0L, absPath)
                            count++
                            return FileVisitResult.CONTINUE
                        }

                        override fun visitFile(
                            file: Path,
                            attrs: BasicFileAttributes
                        ): FileVisitResult {
                            writeEntry(dos, 1, attrs.size(), file.toString())
                            count++
                            return FileVisitResult.CONTINUE
                        }

                        override fun visitFileFailed(
                            file: Path?,
                            exc: IOException?
                        ): FileVisitResult {
                            return FileVisitResult.CONTINUE
                        }
                    }
                )

                dos.flush()
                dos.close()
                Log.d(TAG, "scanFiles completed: $count entries for $rootPath")
            } catch (e: Exception) {
                Log.e(TAG, "scanFiles error after $count entries", e)
                try { resultOut.close() } catch (_: Exception) {}
            }
        }.start()
    }

    private fun writeEntry(dos: DataOutputStream, type: Int, size: Long, path: String) {
        val pathBytes = path.toByteArray(Charsets.UTF_8)
        dos.writeByte(type)
        dos.writeLong(size)
        dos.writeInt(pathBytes.size)
        dos.write(pathBytes)
    }
}
