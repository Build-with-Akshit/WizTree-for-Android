package com.example.wiztree_android

import android.content.ComponentName
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.os.Bundle
import android.os.IBinder
import android.os.ParcelFileDescriptor
import android.util.Log
import androidx.annotation.NonNull
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import rikka.shizuku.Shizuku
import java.io.ByteArrayOutputStream
import java.io.BufferedOutputStream
import java.io.DataOutputStream
import java.io.File
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.example.wiztree_android/fs"
    private val TAG = "WizTree"
    private val SHIZUKU_REQUEST_CODE = 1001
    private var pendingResult: MethodChannel.Result? = null
    private var pendingScanPath: String? = null
    private var shizukuPermissionGranted = false
    private var userService: IUserService? = null

    private val userServiceConnection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
            if (binder != null && binder.pingBinder()) {
                userService = IUserService.Stub.asInterface(binder)
                Log.d(TAG, "UserService connected")
            }
        }
        override fun onServiceDisconnected(name: ComponentName?) {
            userService = null
        }
    }

    private val shizukuPermissionListener =
        Shizuku.OnRequestPermissionResultListener { requestCode, grantResult ->
            if (requestCode == SHIZUKU_REQUEST_CODE) {
                shizukuPermissionGranted = grantResult == PackageManager.PERMISSION_GRANTED
                if (shizukuPermissionGranted) {
                    bindUserService()
                    pendingResult?.let { r -> pendingScanPath?.let { p -> performScan(p, r) } }
                    pendingResult = null; pendingScanPath = null
                } else {
                    runOnUiThread { pendingResult?.error("PERMISSION_DENIED", "Denied", null) }
                    pendingResult = null; pendingScanPath = null
                }
            }
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Shizuku.addRequestPermissionResultListener(shizukuPermissionListener)
        if (checkShizukuPermission()) bindUserService()
    }

    override fun onDestroy() {
        super.onDestroy()
        Shizuku.removeRequestPermissionResultListener(shizukuPermissionListener)
        unbindUserService()
    }

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "checkShizuku" -> {
                    try {
                        val alive = Shizuku.pingBinder()
                        val granted = if (alive) checkShizukuPermission() else false
                        result.success(mapOf("alive" to alive, "granted" to granted))
                    } catch (_: Exception) {
                        result.success(mapOf("alive" to false, "granted" to false))
                    }
                }
                "requestShizukuPermission" -> {
                    try {
                        if (!Shizuku.pingBinder()) {
                            result.error("SHIZUKU_NOT_RUNNING", "Start Shizuku first", null)
                            return@setMethodCallHandler
                        }
                        if (checkShizukuPermission()) { shizukuPermissionGranted = true; result.success(true) }
                        else { Shizuku.requestPermission(SHIZUKU_REQUEST_CODE); result.success(null) }
                    } catch (e: Exception) { result.error("SHIZUKU_ERROR", e.message, null) }
                }
                "scan" -> {
                    val path = call.argument<String>("path") ?: "/"
                    val useShizuku = call.argument<Boolean>("useShizuku") ?: false
                    if (useShizuku) {
                        if (!Shizuku.pingBinder()) { result.error("SHIZUKU_NOT_RUNNING", "Not running", null); return@setMethodCallHandler }
                        if (!checkShizukuPermission()) { pendingResult = result; pendingScanPath = path; Shizuku.requestPermission(SHIZUKU_REQUEST_CODE); return@setMethodCallHandler }
                        shizukuPermissionGranted = true
                        performScan(path, result)
                    } else { performNormalScan(path, result) }
                }
                "getStorageInfo" -> {
                    try {
                        val path = call.argument<String>("path") ?: "/storage/emulated/0"
                        val stat = android.os.StatFs(path)
                        val total = stat.totalBytes
                        val free = stat.availableBytes
                        result.success(mapOf("total" to total, "free" to free, "used" to (total - free)))
                    } catch (e: Exception) {
                        result.error("STORAGE_ERROR", e.message, null)
                    }
                }
                "deleteFile" -> {
                    val filePath = call.argument<String>("path") ?: ""
                    val useShizuku = call.argument<Boolean>("useShizuku") ?: false
                    thread {
                        try {
                            val success = if (useShizuku && userService != null) {
                                val pipe = android.os.ParcelFileDescriptor.createPipe()
                                val errPipe = android.os.ParcelFileDescriptor.createPipe()
                                userService!!.executeCommand(arrayOf("rm", "-rf", filePath), null, null, pipe[1], errPipe[1])
                                pipe[1].close(); errPipe[1].close()
                                pipe[0].close(); errPipe[0].close()
                                true
                            } else {
                                File(filePath).deleteRecursively()
                            }
                            runOnUiThread { result.success(success) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("DELETE_ERROR", e.message, null) }
                        }
                    }
                }
                "openFile" -> {
                    try {
                        val filePath = call.argument<String>("path") ?: ""
                        val file = File(filePath)
                        val uri = androidx.core.content.FileProvider.getUriForFile(
                            this, "$packageName.fileprovider", file
                        )
                        val mime = contentResolver.getType(uri) ?: "*/*"
                        val intent = android.content.Intent(android.content.Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, mime)
                            addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("OPEN_ERROR", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun checkShizukuPermission(): Boolean = try { Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED } catch (_: Exception) { false }

    private fun bindUserService() {
        if (userService != null) return
        try {
            Shizuku.bindUserService(
                Shizuku.UserServiceArgs(ComponentName(packageName, UserService::class.java.name))
                    .daemon(false).processNameSuffix("service").debuggable(BuildConfig.DEBUG).version(1),
                userServiceConnection
            )
        } catch (e: Exception) { Log.e(TAG, "Bind failed", e) }
    }

    private fun unbindUserService() {
        try { Shizuku.unbindUserService(Shizuku.UserServiceArgs(ComponentName(packageName, UserService::class.java.name)), userServiceConnection, true) } catch (_: Exception) {}
        userService = null
    }

    private fun waitForUserService(): IUserService {
        if (userService == null) runOnUiThread { bindUserService() }
        for (i in 0 until 50) { userService?.let { return it }; Thread.sleep(100) }
        throw IllegalStateException("UserService connect timeout")
    }

    private fun performScan(rootPath: String, result: MethodChannel.Result) {
        thread {
            try {
                val svc = waitForUserService()
                val pipe = ParcelFileDescriptor.createPipe()
                svc.scanFiles(rootPath, 15, pipe[1]); pipe[1].close()
                val bytes = ParcelFileDescriptor.AutoCloseInputStream(pipe[0]).readBytes()
                Log.d(TAG, "Shizuku scan: ${bytes.size} bytes")
                runOnUiThread { result.success(bytes) }
            } catch (e: Exception) {
                Log.e(TAG, "Scan error", e)
                runOnUiThread { result.error("SCAN_ERROR", e.message ?: "Unknown", null) }
            }
        }
    }

    private fun performNormalScan(rootPath: String, result: MethodChannel.Result) {
        thread {
            try {
                val baos = ByteArrayOutputStream()
                val dos = DataOutputStream(BufferedOutputStream(baos, 8192))
                val root = File(rootPath)
                if (root.exists()) {
                    root.walkTopDown().forEach { file ->
                        try {
                            val pathBytes = file.absolutePath.toByteArray(Charsets.UTF_8)
                            dos.writeByte(if (file.isDirectory) 0 else 1)
                            dos.writeLong(if (file.isDirectory) 0L else file.length())
                            dos.writeInt(pathBytes.size)
                            dos.write(pathBytes)
                        } catch (_: Exception) {}
                    }
                }
                dos.flush()
                Log.d(TAG, "Normal scan: ${baos.size()} bytes")
                runOnUiThread { result.success(baos.toByteArray()) }
            } catch (e: Exception) {
                runOnUiThread { result.error("SCAN_ERROR", e.message, null) }
            }
        }
    }
}
