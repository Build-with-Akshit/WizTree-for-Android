package com.example.wiztree_android

import android.content.ComponentName
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.ParcelFileDescriptor
import android.util.Log
import androidx.annotation.NonNull
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import rikka.shizuku.Shizuku
import java.io.BufferedReader
import java.io.InputStreamReader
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
                Log.d(TAG, "Shizuku UserService connected")
            }
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            userService = null
            Log.d(TAG, "Shizuku UserService disconnected")
        }
    }

    private val shizukuPermissionListener =
        Shizuku.OnRequestPermissionResultListener { requestCode, grantResult ->
            if (requestCode == SHIZUKU_REQUEST_CODE) {
                shizukuPermissionGranted = grantResult == PackageManager.PERMISSION_GRANTED
                if (shizukuPermissionGranted) {
                    bindUserService()
                    if (pendingResult != null && pendingScanPath != null) {
                        performScan(pendingScanPath!!, pendingResult!!)
                        pendingResult = null
                        pendingScanPath = null
                    }
                } else if (!shizukuPermissionGranted && pendingResult != null) {
                    runOnUiThread {
                        pendingResult?.error("PERMISSION_DENIED", "Shizuku permission was denied", null)
                        pendingResult = null
                        pendingScanPath = null
                    }
                }
            }
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Shizuku.addRequestPermissionResultListener(shizukuPermissionListener)
        if (checkShizukuPermission()) {
            bindUserService()
        }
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
                    } catch (e: Exception) {
                        result.success(mapOf("alive" to false, "granted" to false))
                    }
                }
                "requestShizukuPermission" -> {
                    try {
                        if (!Shizuku.pingBinder()) {
                            result.error("SHIZUKU_NOT_RUNNING", "Shizuku is not running. Please start Shizuku app first.", null)
                            return@setMethodCallHandler
                        }
                        if (checkShizukuPermission()) {
                            shizukuPermissionGranted = true
                            result.success(true)
                        } else {
                            Shizuku.requestPermission(SHIZUKU_REQUEST_CODE)
                            result.success(null)
                        }
                    } catch (e: Exception) {
                        result.error("SHIZUKU_ERROR", e.message, null)
                    }
                }
                "scan" -> {
                    val path = call.argument<String>("path") ?: "/"
                    val useShizuku = call.argument<Boolean>("useShizuku") ?: false

                    if (useShizuku) {
                        if (!Shizuku.pingBinder()) {
                            result.error("SHIZUKU_NOT_RUNNING", "Shizuku is not running", null)
                            return@setMethodCallHandler
                        }
                        if (!checkShizukuPermission()) {
                            pendingResult = result
                            pendingScanPath = path
                            Shizuku.requestPermission(SHIZUKU_REQUEST_CODE)
                            return@setMethodCallHandler
                        }
                        shizukuPermissionGranted = true
                        performScan(path, result)
                    } else {
                        performNormalScan(path, result)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun checkShizukuPermission(): Boolean {
        return try {
            Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED
        } catch (e: Exception) {
            false
        }
    }

    private fun bindUserService() {
        if (userService != null) return
        try {
            val args = Shizuku.UserServiceArgs(ComponentName(packageName, UserService::class.java.name))
                .daemon(false)
                .processNameSuffix("service")
                .debuggable(BuildConfig.DEBUG) // Use BuildConfig.DEBUG
                .version(1)
            Shizuku.bindUserService(args, userServiceConnection)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to bind UserService", e)
        }
    }

    private fun unbindUserService() {
        if (userService != null) {
            try {
                Shizuku.unbindUserService(Shizuku.UserServiceArgs(ComponentName(packageName, UserService::class.java.name)), userServiceConnection, true)
            } catch (e: Exception) {
                // Ignore
            }
            userService = null
        }
    }


    private fun waitForUserService(): IUserService {
        // If not bound yet, try to bind now
        if (userService == null) {
            runOnUiThread { bindUserService() }
        }
        // Wait up to 5 seconds for the service to connect
        for (i in 0 until 50) {
            val svc = userService
            if (svc != null) return svc
            Thread.sleep(100)
        }
        throw IllegalStateException("Shizuku UserService failed to connect after 5 seconds. Is Shizuku running?")
    }

    private fun performScan(rootPath: String, result: MethodChannel.Result) {
        thread {
            try {
                Log.d(TAG, "Starting Shizuku scan of: $rootPath")
                val svc = waitForUserService()
                Log.d(TAG, "UserService connected, starting scan...")
                val files = scanWithShizuku(svc, rootPath)
                Log.d(TAG, "Shizuku scan found ${files.size} entries")
                runOnUiThread {
                    result.success(files)
                }
            } catch (e: Exception) {
                Log.e(TAG, "Shizuku scan error", e)
                runOnUiThread {
                    result.error("SCAN_ERROR", e.message ?: "Unknown scan error", null)
                }
            }
        }
    }

    private fun performNormalScan(rootPath: String, result: MethodChannel.Result) {
        thread {
            try {
                val files = scanStorage(rootPath)
                runOnUiThread {
                    result.success(files)
                }
            } catch (e: Exception) {
                runOnUiThread {
                    result.error("SCAN_ERROR", e.message, null)
                }
            }
        }
    }

    private fun scanWithShizuku(svc: IUserService, rootPath: String): List<Map<String, Any>> {
        val fileList = ArrayList<Map<String, Any>>()

        val pipe = ParcelFileDescriptor.createPipe()
        svc.scanFiles(rootPath, 15, pipe[1])
        pipe[1].close()

        val reader = BufferedReader(InputStreamReader(ParcelFileDescriptor.AutoCloseInputStream(pipe[0])))
        reader.useLines { lines ->
            lines.forEach { line ->
                val parts = line.split("|", limit = 3)
                if (parts.size == 3) {
                    val isDir = parts[0] == "D"
                    val size = parts[1].toLongOrNull() ?: 0L
                    val path = parts[2]
                    val fileInfo = HashMap<String, Any>()
                    fileInfo["path"] = path
                    fileInfo["size"] = size
                    fileInfo["isDir"] = isDir
                    fileList.add(fileInfo)
                }
            }
        }

        Log.d(TAG, "Scan complete, found ${fileList.size} items")
        return fileList
    }

    private fun scanStorage(rootPath: String): List<Map<String, Any>> {
        val fileList = ArrayList<Map<String, Any>>()
        val root = File(rootPath)

        if (!root.exists()) return fileList

        root.walkTopDown().forEach { file ->
            try {
                val fileInfo = HashMap<String, Any>()
                fileInfo["path"] = file.absolutePath
                fileInfo["size"] = file.length()
                fileInfo["isDir"] = file.isDirectory
                fileList.add(fileInfo)
            } catch (e: Exception) {
                // Skip files we can't access
            }
        }
        return fileList
    }
}
