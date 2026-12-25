package edu.faceattend.classroom

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.text.format.DateFormat
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.util.Locale
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec
import kotlin.concurrent.thread
import org.json.JSONObject

/** Gives the Flutter app what only Android can do. All rules and screens are in Dart. */
class MainActivity : FlutterActivity() {
    private class Notice(message: String) : Exception(message)

    private val main = Handler(Looper.getMainLooper())
    private val storage = Executors.newSingleThreadExecutor()
    private val vision = Executors.newSingleThreadExecutor()
    private val vault by lazy { Vault(applicationContext) }
    private val faces by lazy { FaceModels(applicationContext) }
    private val pickers by lazy { Pickers(this) }
    private val printer by lazy { ReportPrinter(this) }
    private var channel: MethodChannel? = null
    private var kiosk = false
    private var asked: (() -> Unit)? = null
    private var stoppedAt = 0L
    private var document: MethodChannel.Result? = null
    private var export: String? = null

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        window.decorView.setBackgroundColor(0xfff5f8f8.toInt())
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "faceattend/device").also {
            it.setMethodCallHandler { call, result ->
                try {
                    handle(call, result)
                } catch (e: Exception) {
                    fail(result, e)
                }
            }
        }
    }

    private val modes get() = getSharedPreferences("mode", Context.MODE_PRIVATE)

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        fun text(name: String) = call.argument<String>(name)!!
        when (call.method) {
            "start" -> result.success(mapOf(
                "campus" to modes.getString("server", CAMPUS),
                "release" to Build.VERSION.RELEASE,
                "datePattern" to pattern("yyyyMMdd"),
                "timePattern" to pattern(if (DateFormat.is24HourFormat(this)) "HHmm" else "hhmm"),
                "reminding" to Reminders.on(this),
            ))
            "remind" -> {
                val items = call.argument<List<Map<String, Any?>>>("items")
                if (items == null) {
                    Reminders.replace(this, null)
                    return result.success(false)
                }
                val needed = if (Build.VERSION.SDK_INT >= 33) arrayOf(Manifest.permission.POST_NOTIFICATIONS) else emptyArray()
                withPermission(needed) { allowed ->
                    Reminders.replace(this, items.takeIf { allowed })
                    result.success(allowed)
                }
            }
            "locate" -> withPermission(
                arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION)) { allowed ->
                if (!allowed) fail(result, Notice("Allow precise location for FaceAttend in Android settings, then try again."))
                else Locator(this).find { place ->
                    if (place == null) fail(result, Notice("Turn on location, stand near a window and try again."))
                    else if (Locator.fake(place)) fail(result, Notice("This phone reports a simulated location. Switch that off first."))
                    else result.success(mapOf("lat" to place.latitude, "lng" to place.longitude, "acc" to place.accuracy.toDouble()))
                }
            }
            "setCampus" -> storage.reply(result) {
                if (!modes.edit().putString("server", text("origin")).commit()) throw IOException()
            }
            "vaultPrepare" -> storage.reply(result) { vault.prepareLogin(text("user"), text("password")) }
            "vaultRead" -> storage.reply(result) { vault.read() }
            "vaultWrite" -> storage.reply(result) { vault.write(text("diff")) }
            "vaultPasswordMode" -> storage.reply(result) { vault.passwordMode() }
            "pbkdf2" -> storage.reply(result) {
                Portal.hash(text("password"), text("salt"), call.argument<Int>("rounds")!!)
            }
            "aesGcm" -> storage.reply(result) {
                Cipher.getInstance("AES/GCM/NoPadding").run {
                    init(
                        if (call.argument<Boolean>("encrypt")!!) Cipher.ENCRYPT_MODE else Cipher.DECRYPT_MODE,
                        SecretKeySpec(call.argument<ByteArray>("key")!!, "AES"),
                        GCMParameterSpec(128, call.argument<ByteArray>("iv")!!),
                    )
                    doFinal(call.argument<ByteArray>("data")!!)
                }
            }
            "outbox" -> storage.reply(result) {
                val args = JSONObject().put("value", call.argument<String>("value"))
                val reply = Outbox.request(this, text("campus"), text("user"), text("op"), args)
                if (reply.has("value")) reply.getString("value") else null
            }
            "kiosk" -> {
                kiosk = call.argument<Boolean>("on")!!
                val awake = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                if (kiosk) window.addFlags(awake or WindowManager.LayoutParams.FLAG_SECURE)
                else window.clearFlags(awake)
                result.success(null)
            }
            "protect" -> {
                if (call.argument<Boolean>("on")!!) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                else if (!kiosk) window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                result.success(null)
            }
            "minimize" -> {
                moveTaskToBack(true)
                result.success(null)
            }
            "saveFile" -> {
                if (export != null) throw Notice("A file is already being saved.")
                export = text("content")
                openPicker(result, SAVE, Intent(Intent.ACTION_CREATE_DOCUMENT).setType(text("mime"))
                    .putExtra(Intent.EXTRA_TITLE, text("name")))
            }
            "openFile" -> openPicker(result, OPEN, Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*"))
            "printHtml" -> printer.print(text("html")) { error ->
                if (error == null) result.success(null)
                else fail(result, Notice("Printing unavailable. Use CSV export."))
            }
            "pickOne" -> pickers.one(call.argument<List<String>>("labels")!!, call.argument<Int>("selected")!!,
                result::success)
            "pickDate" -> pickers.date(text("value"), call.argument("min"), call.argument("max"), result::success)
            "pickTime" -> pickers.time(text("value"), result::success)
            "loadModel" -> vision.reply(result) { faces.load(text("name"), call.argument<Boolean>("compatible")!!) }
            "runModel" -> vision.reply(result) {
                faces.run(text("name"), call.argument<ByteArray>("images")!!, call.argument<List<Int>>("shape")!!)
            }
            else -> result.notImplemented()
        }
    }

    /** Asks for what is missing, then says whether the first permission is granted. */
    private fun withPermission(names: Array<String>, next: (Boolean) -> Unit) {
        fun granted() = names.isEmpty() || checkSelfPermission(names[0]) == PackageManager.PERMISSION_GRANTED
        if (granted()) return next(true)
        asked?.invoke()
        asked = { next(granted()) }
        requestPermissions(names, ASK)
    }

    override fun onRequestPermissionsResult(request: Int, names: Array<String>, results: IntArray) {
        super.onRequestPermissionsResult(request, names, results)
        if (request != ASK) return
        val next = asked
        asked = null
        next?.invoke()
    }

    private fun pattern(skeleton: String) = DateFormat.getBestDateTimePattern(Locale.getDefault(), skeleton)

    /** Runs work off the UI thread and answers on it. */
    private fun java.util.concurrent.Executor.reply(result: MethodChannel.Result, work: () -> Any?) = execute {
        try {
            val value = work().takeUnless { it == Unit }
            main.post { result.success(value) }
        } catch (e: Exception) {
            main.post { fail(result, e) }
        }
    }

    private fun fail(result: MethodChannel.Result, e: Exception) = when (e) {
        is Portal.Reject -> result.error(e.code, e.message, null)
        is Notice -> result.error("notice", e.message, null)
        else -> result.error("failure", e.javaClass.simpleName, null)
    }

    private fun openPicker(result: MethodChannel.Result, request: Int, intent: Intent) {
        document?.success(null)
        document = null
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent.addCategory(Intent.CATEGORY_OPENABLE), request)
            document = result
        } catch (_: Exception) {
            export = null
            throw Notice("No document picker is installed.")
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(request: Int, code: Int, intent: Intent?) {
        if (request != SAVE && request != OPEN) {
            @Suppress("DEPRECATION")
            return super.onActivityResult(request, code, intent)
        }
        val result = document ?: return
        val output = export
        document = null
        export = null
        val uri = intent?.data
        if (code != RESULT_OK || uri == null) return result.success(null)
        if (uri.scheme != "content") return fail(result, Notice("Choose a document in Files."))
        thread(name = "document-io") {
            try {
                val value: Any? = if (request == SAVE) {
                    (contentResolver.openOutputStream(uri, "wt") ?: throw IOException()).use {
                        it.write(output!!.toByteArray())
                    }
                    true
                } else {
                    val bytes = ByteArrayOutputStream()
                    (contentResolver.openInputStream(uri) ?: throw IOException()).use { input ->
                        val block = ByteArray(16384)
                        while (true) {
                            val length = input.read(block)
                            if (length == -1) break
                            if (bytes.size() + length > 16000000) throw IOException()
                            bytes.write(block, 0, length)
                        }
                    }
                    bytes.toString("UTF-8")
                }
                main.post { result.success(value) }
            } catch (_: Exception) {
                main.post { fail(result, Notice("File unavailable. Check access and the 16 MB import limit.")) }
            }
        }
    }

    override fun onStop() {
        stoppedAt = SystemClock.elapsedRealtime()
        channel?.invokeMethod("sleep", null)
        super.onStop()
    }

    override fun onResume() {
        super.onResume()
        if (stoppedAt > 0) channel?.invokeMethod("wake", SystemClock.elapsedRealtime() - stoppedAt >= 60000)
        stoppedAt = 0
    }

    override fun onDestroy() {
        channel?.setMethodCallHandler(null)
        channel = null
        storage.execute { vault.close() }
        storage.shutdown()
        vision.execute { faces.close() }
        vision.shutdown()
        super.onDestroy()
    }

    private companion object {
        const val OPEN = 8
        const val SAVE = 9
        const val ASK = 10
        /** Address of your campus server. Empty: records stay on this device. */
        const val CAMPUS = ""
    }
}
