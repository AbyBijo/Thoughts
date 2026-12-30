package com.thoughts.chat

import android.app.Activity
import android.app.KeyguardManager
import android.content.Intent
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.OpenableColumns
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Thoughts platform channel `thoughts/platform`:
 * - getFilesDir: app-private files directory (notes storage)
 * - pickFile / saveFile: Storage Access Framework, no permissions
 * - shareText / openUrl: system share sheet / browser
 * - getSharedText: ACTION_SEND text/plain, consumed once;
 *   later shares are pushed to Dart as `sharedText`
 * - getNewThought: launcher shortcut, consumed once;
 *   later taps are pushed to Dart as `newThought`
 * - setSecure: FLAG_SECURE (recents blur) tied to app lock
 * - biometricAvailable / biometricAuth: framework BiometricPrompt
 *   (API 28+), PIN fallback lives in Dart
 * - vibrate: native haptic patterns (tick/thud/success/confirm).
 *   Flutter's HapticFeedback is a request to the system
 *   touch-feedback service and is silently ignored when touch
 *   vibration is off / on some OEM skins; vibrating directly
 *   (VIBRATE permission) is felt regardless. The in-app toggle
 *   gates every call in Dart (Feel), never here.
 */
class MainActivity : FlutterActivity() {

    private var channel: MethodChannel? = null
    private var pendingResult: MethodChannel.Result? = null
    private var pendingSaveBytes: ByteArray? = null
    private var pendingSaveName: String? = null
    private var pendingSharedText: String? = null
    private var pendingNewThought = false
    private var engineReady = false

    companion object {
        private const val REQ_PICK = 4201
        private const val REQ_SAVE = 4202
        const val ACTION_NEW_THOUGHT = "com.thoughts.chat.NEW_THOUGHT"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleIntent(intent, initial = true)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent, initial = false)
    }

    private fun handleIntent(intent: Intent?, initial: Boolean) {
        if (intent == null) return
        if (intent.action == Intent.ACTION_SEND &&
            intent.type == "text/plain"
        ) {
            val text = intent.getStringExtra(Intent.EXTRA_TEXT)
            if (!text.isNullOrBlank()) {
                if (!initial && engineReady) {
                    channel?.invokeMethod("sharedText", text)
                } else {
                    pendingSharedText = text
                }
            }
        }
        if (intent.action == ACTION_NEW_THOUGHT) {
            if (!initial && engineReady) {
                channel?.invokeMethod("newThought", null)
            } else {
                pendingNewThought = true
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "thoughts/platform"
        )
        channel = ch
        engineReady = true
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "getFilesDir" -> result.success(filesDir.absolutePath)
                "getSharedText" -> {
                    result.success(pendingSharedText)
                    pendingSharedText = null
                }
                "getNewThought" -> {
                    result.success(pendingNewThought)
                    pendingNewThought = false
                }
                "pickFile" -> {
                    if (pendingResult != null) {
                        result.error("busy", "A file operation is already open", null)
                    } else {
                        pendingResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                        }
                        try {
                            startActivityForResult(intent, REQ_PICK)
                        } catch (e: Exception) {
                            pendingResult = null
                            result.error("no_picker", e.message, null)
                        }
                    }
                }
                "saveFile" -> {
                    if (pendingResult != null) {
                        result.error("busy", "A file operation is already open", null)
                    } else {
                        val mime = call.argument<String>("mime")
                            ?.takeIf { it.contains("/") && !it.contains("*") }
                            ?: "application/octet-stream"
                        val name = ensureExtension(
                            call.argument<String>("name") ?: "thoughts-backup",
                            mime
                        )
                        pendingResult = result
                        pendingSaveBytes = call.argument<ByteArray>("bytes")
                        pendingSaveName = name
                        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = mime
                            putExtra(Intent.EXTRA_TITLE, name)
                        }
                        try {
                            startActivityForResult(intent, REQ_SAVE)
                        } catch (e: Exception) {
                            pendingResult = null
                            pendingSaveBytes = null
                            pendingSaveName = null
                            result.error("no_picker", e.message, null)
                        }
                    }
                }
                "shareText" -> {
                    try {
                        val text = call.argument<String>("text") ?: ""
                        val send = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, text)
                        }
                        startActivity(Intent.createChooser(send, "Share thought"))
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "openUrl" -> {
                    try {
                        val url = call.argument<String>("url") ?: ""
                        val uri = Uri.parse(url)
                        if (uri.scheme != "https" && uri.scheme != "http") {
                            throw IllegalArgumentException("Only web links")
                        }
                        startActivity(Intent(Intent.ACTION_VIEW, uri))
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "setSecure" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    if (enabled) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(true)
                }
                "vibrate" -> {
                    vibrate(call.argument<String>("kind") ?: "tick")
                    result.success(true)
                }
                "biometricAvailable" -> result.success(biometricAvailable())
                "biometricAuth" -> biometricAuth(result)
                else -> result.notImplemented()
            }
        }
    }

    private fun vibrate(kind: String) {
        try {
            val vibrator: Vibrator? =
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    getSystemService(VibratorManager::class.java)
                        ?.defaultVibrator
                } else {
                    @Suppress("DEPRECATION")
                    getSystemService(VIBRATOR_SERVICE) as? Vibrator
                }
            if (vibrator == null || !vibrator.hasVibrator()) return
            // Distinct, clearly felt patterns. Amplitudes are
            // 1..255; timings in ms (waveform: wait, buzz, wait,
            // buzz). Tick stays short/light because it fires on
            // ordinary taps; confirm is the strongest double.
            val timings: LongArray
            val amplitudes: IntArray
            when (kind) {
                "thud" -> {
                    timings = longArrayOf(0, 35)
                    amplitudes = intArrayOf(0, 200)
                }
                "success" -> {
                    timings = longArrayOf(0, 25, 60, 35)
                    amplitudes = intArrayOf(0, 160, 0, 200)
                }
                "confirm" -> {
                    timings = longArrayOf(0, 40, 50, 55)
                    amplitudes = intArrayOf(0, 220, 0, 255)
                }
                else -> { // tick
                    timings = longArrayOf(0, 14)
                    amplitudes = intArrayOf(0, 110)
                }
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vibrator.vibrate(
                    VibrationEffect.createWaveform(timings, amplitudes, -1)
                )
            } else {
                @Suppress("DEPRECATION")
                vibrator.vibrate(timings, -1)
            }
        } catch (_: Exception) {
            // A haptic must never crash the app.
        }
    }

    private fun biometricAvailable(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return false
        val keyguard = getSystemService(KeyguardManager::class.java)
        if (keyguard == null || !keyguard.isDeviceSecure) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val manager = getSystemService(BiometricManager::class.java)
                ?: return false
            return manager.canAuthenticate() ==
                BiometricManager.BIOMETRIC_SUCCESS
        }
        return true
    }

    private fun biometricAuth(result: MethodChannel.Result) {
        if (!biometricAvailable()) {
            result.success(false)
            return
        }
        var replied = false
        fun reply(value: Boolean) {
            if (!replied) {
                replied = true
                runOnUiThread { result.success(value) }
            }
        }
        try {
            val prompt = BiometricPrompt.Builder(this)
                .setTitle("Unlock Thoughts")
                .setSubtitle("Use your fingerprint or face")
                .setNegativeButton("Use PIN", mainExecutor) { _, _ ->
                    reply(false)
                }
                .build()
            prompt.authenticate(
                CancellationSignal(),
                Executors.newSingleThreadExecutor(),
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(
                        authResult: BiometricPrompt.AuthenticationResult?
                    ) {
                        reply(true)
                    }

                    override fun onAuthenticationError(
                        errorCode: Int, errString: CharSequence?
                    ) {
                        reply(false)
                    }
                }
            )
        } catch (e: Exception) {
            reply(false)
        }
    }

    private fun ensureExtension(name: String, mime: String): String {
        val ext = when (mime) {
            "text/plain" -> "txt"
            "application/json" -> "json"
            else -> null
        } ?: return name
        return if (name.lowercase().endsWith(".$ext")) name
        else "${name.substringBeforeLast('.', name)}.$ext"
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(
        requestCode: Int, resultCode: Int, data: Intent?
    ) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_PICK && requestCode != REQ_SAVE) return
        val result = pendingResult ?: return
        pendingResult = null
        val uri: Uri? = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pendingSaveBytes = null
            pendingSaveName = null
            result.success(null)
            return
        }
        try {
            if (requestCode == REQ_PICK) {
                var name = "backup.json"
                contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                    val idx =
                        cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0 && cursor.moveToFirst()) {
                        name = cursor.getString(idx) ?: name
                    }
                }
                val bytes =
                    contentResolver.openInputStream(uri)?.use { it.readBytes() }
                        ?: ByteArray(0)
                result.success(mapOf("name" to name, "bytes" to bytes))
            } else {
                val bytes = pendingSaveBytes ?: ByteArray(0)
                pendingSaveBytes = null
                val fallbackName = pendingSaveName ?: "thoughts-backup"
                pendingSaveName = null
                val stream = contentResolver.openOutputStream(uri, "wt")
                    ?: throw IllegalStateException("Could not open the chosen file")
                stream.use { out ->
                    out.write(bytes)
                    out.flush()
                }
                val written = try {
                    contentResolver.openFileDescriptor(uri, "r")?.use {
                        it.statSize
                    } ?: -1L
                } catch (_: Exception) {
                    -1L
                }
                if (written >= 0 && written != bytes.size.toLong()) {
                    throw IllegalStateException(
                        "Save incomplete ($written of ${bytes.size} bytes); please try again"
                    )
                }
                var displayName = fallbackName
                contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                    val idx =
                        cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0 && cursor.moveToFirst()) {
                        displayName = cursor.getString(idx) ?: displayName
                    }
                }
                result.success(displayName)
            }
        } catch (e: Exception) {
            pendingSaveBytes = null
            pendingSaveName = null
            result.error("file_failed", e.message, null)
        }
    }
}
