// SPDX-FileCopyrightText: 2026 The KJT team, Knowing Jesus Today
// SPDX-License-Identifier: GPL-2.0-or-later

package today.knowingjesus.safe_travels

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import com.googlecode.tesseract.android.TessBaseAPI
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var photo: MethodChannel.Result? = null
    private var sounds: Sounds? = null
    private var askingPhoto: Pair<MethodCall, MethodChannel.Result>? = null

    /** What another app shared, handed over once: files, or a text. */
    private fun shared(): List<ByteArray>? {
        val i = intent ?: return null
        if (i.action != Intent.ACTION_SEND && i.action != Intent.ACTION_SEND_MULTIPLE || i.getBooleanExtra(TAKEN, false)) return null
        i.putExtra(TAKEN, true)
        @Suppress("DEPRECATION")
        val l = if (i.action == Intent.ACTION_SEND) listOfNotNull(i.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))
        else i.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM).orEmpty().filterNotNull()
        if (l.isEmpty()) return i.getStringExtra(Intent.EXTRA_TEXT)?.take(200_000)?.toByteArray()?.let { listOf(it) }
        // One that cannot be read does not stop the others.
        val out = l.take(20).mapNotNull { u -> try { file(u) } catch (e: Exception) { null } }
        if (out.isEmpty()) throw java.io.IOException("nothing could be read")
        return out
    }

    private fun file(u: Uri): ByteArray? {
        // Only files another app hands over, never the app's own.
        if (u.scheme != "content" || u.authority?.startsWith(packageName) == true) return null
        return contentResolver.openInputStream(u)?.use { s ->
            val out = java.io.ByteArrayOutputStream()
            val part = ByteArray(65536)
            while (out.size() < 25_000_000) {
                val n = s.read(part)
                if (n < 0) return@use out.toByteArray()
                out.write(part, 0, n)
            }
            null
        }
    }

    /** The fingerprint of whoever signed this app, to tell the original from a changed copy. */
    private fun signer(): String {
        @Suppress("DEPRECATION")
        val all = if (Build.VERSION.SDK_INT >= 28)
            packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNING_CERTIFICATES).signingInfo?.apkContentsSigners
        else packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES).signatures
        val one = all?.singleOrNull() ?: return ""
        return java.security.MessageDigest.getInstance("SHA-256").digest(one.toByteArray()).joinToString("") { "%02x".format(it) }
    }

    /** Printed words in a picture. Tesseract works on the phone alone; nothing is sent. */
    private fun words(png: ByteArray, data: String): String {
        val b = BitmapFactory.decodeByteArray(png, 0, png.size) ?: return ""
        val t = TessBaseAPI()
        try {
            if (!t.init(data, "eng")) return ""
            t.setImage(b)
            return t.utF8Text ?: ""
        } finally {
            t.recycle()
            b.recycle()
        }
    }

    private var saving: Pair<MethodChannel.Result, String>? = null

    private var sky: Sky? = null
    private var askingSky: MethodChannel.Result? = null

    private fun openSky(result: MethodChannel.Result) {
        if (checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
            sky!!.open(result)
            return
        }
        askingSky?.error("denied", null, null)
        askingSky = result
        requestPermissions(arrayOf(Manifest.permission.CAMERA), SKY)
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        sky = Sky(this, engine.renderer)
        sounds = Sounds(applicationContext, engine.dartExecutor.binaryMessenger)
        EventChannel(engine.dartExecutor.binaryMessenger, "safe_travels/sky").setStreamHandler(sky)
        MethodChannel(engine.dartExecutor.binaryMessenger, "safe_travels/native")
            .setMethodCallHandler { call, result ->
                try {
                    handle(call, result)
                } catch (e: Exception) {
                    result.error("failed", e.javaClass.simpleName, null)
                }
            }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "wrap" -> result.success(DeviceKey.lock(call.arguments as ByteArray))
            "unwrap" -> result.success(DeviceKey.open(call.arguments as ByteArray))
            "fingerThere" -> result.success(Finger.there(this))
            "fingerLock" -> Finger.lock(this, call.argument<ByteArray>("data")!!, call.argument<String>("title")!!, call.argument<String>("no")!!, result)
            "fingerOpen" -> Finger.open(this, call.argument<ByteArray>("data")!!, call.argument<String>("title")!!, call.argument<String>("no")!!, result)
            "hideRecent" -> {
                if (Build.VERSION.SDK_INT >= 33) setRecentsScreenshotEnabled(!(call.arguments as Boolean))
                result.success(null)
            }
            "photo" -> {
                // Android asks this of every app that names the camera, even for opening the camera app.
                if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
                    askingPhoto?.second?.success(null)
                    askingPhoto = Pair(call, result)
                    requestPermissions(arrayOf(Manifest.permission.CAMERA), PHOTO)
                    return
                }
                photo?.success(null)
                photo = result
                Shelf.file(this, Shelf.PHOTO).delete()
                val u = Shelf.link(this, Shelf.PHOTO)
                val i = Intent(MediaStore.ACTION_IMAGE_CAPTURE).putExtra(MediaStore.EXTRA_OUTPUT, u)
                    .addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                i.clipData = ClipData.newRawUri(null, u)
                try {
                    @Suppress("DEPRECATION")
                    startActivityForResult(i, PHOTO)
                } catch (e: Exception) {
                    photo = null
                    result.error("none", null, null)
                }
            }
            "words" -> {
                val png = call.argument<ByteArray>("png")!!
                val data = call.argument<String>("data")!!
                // Takes a few seconds, so it runs beside the screen.
                Thread {
                    val text = try {
                        words(png, data)
                    } catch (e: Throwable) {
                        ""
                    }
                    runOnUiThread { result.success(text) }
                }.start()
            }
            "language" -> {
                Words.keep(this, call.arguments as String)
                result.success(null)
            }
            "shared" -> result.success(shared())
            "sharePicture" -> {
                Shelf.file(this, Shelf.PICTURE).writeBytes(call.arguments as ByteArray)
                val u = Shelf.link(this, Shelf.PICTURE)
                val i = Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM, u)
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                i.clipData = ClipData.newRawUri(null, u)
                startActivity(Intent.createChooser(i, null))
                result.success(null)
            }
            "save" -> {
                saving?.first?.success(false)
                saving = Pair(result, call.argument<String>("text")!!)
                val i = Intent(Intent.ACTION_CREATE_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType("application/octet-stream")
                    .putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
                @Suppress("DEPRECATION")
                startActivityForResult(i, SAVE)
            }
            "askNotify" -> {
                if (Build.VERSION.SDK_INT >= 33) {
                    requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7)
                }
                result.success(null)
            }
            "notify" -> {
                if (Build.VERSION.SDK_INT < 26) return result.success(null)
                FlightWatch.channels(this)
                val m = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                val open = PendingIntent.getActivity(
                    this, 0, Intent(this, MainActivity::class.java)
                        .setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                    PendingIntent.FLAG_IMMUTABLE
                )
                val body = call.argument<String>("body")!!
                m.notify(
                    body.hashCode(),
                    android.app.Notification.Builder(this, "flights")
                        .setSmallIcon(R.drawable.ic_stat_plane)
                        .setContentTitle(call.argument<String>("title"))
                        .setContentText(body)
                        .setContentIntent(open)
                        .setAutoCancel(true)
                        .build()
                )
                result.success(null)
            }
            "watch" -> {
                val i = Intent(this, FlightWatch::class.java)
                val items = call.argument<String>("items")!!
                Kept.save(this, "watch", items, call.argument<Boolean>("backup") ?: true)
                if (items == "[]") {
                    stopService(i)
                } else {
                    i.putExtra("items", items).putExtra("backup", call.argument<Boolean>("backup") ?: true)
                    if (Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i)
                }
                result.success(null)
            }
            "locate" -> locate(result)
            "lastPlace" -> result.success(lastPlace())
            "skyOpen" -> openSky(result)
            "skyClose" -> {
                sky?.close()
                result.success(null)
            }
            "signer" -> result.success(signer())
            "skyNorth" -> result.success(sky!!.north(call.argument<Double>("lat")!!, call.argument<Double>("lon")!!))
            "locateStop" -> {
                locateStop()
                result.success(null)
            }
            "share" -> {
                val i = Intent(Intent.ACTION_SEND).setType("text/plain")
                    .putExtra(Intent.EXTRA_TEXT, call.arguments as String)
                startActivity(Intent.createChooser(i, null))
                result.success(null)
            }
            "plan" -> {
                Wake.plan(this, call.argument<String>("items")!!, call.argument<Boolean>("backup") ?: true)
                result.success(null)
            }
            "install" -> {
                install(File(call.arguments as String))
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private var asking: MethodChannel.Result? = null
    private var fix: Location? = null
    private var searching = false
    private val places by lazy { getSystemService(Context.LOCATION_SERVICE) as LocationManager }
    private val listener = object : LocationListener {
        override fun onLocationChanged(l: Location) {
            fix = l
        }

        // Older versions of Android call these, and stop when they are missing.
        @Deprecated("Deprecated in Java")
        override fun onStatusChanged(p: String?, s: Int, e: Bundle?) {}
        override fun onProviderEnabled(p: String) {}
        override fun onProviderDisabled(p: String) {}
    }

    /** The position from the satellite receiver alone: no network and no Google service is asked. */
    private fun locate(result: MethodChannel.Result) {
        if (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            asking?.error("denied", null, null)
            asking = result
            requestPermissions(
                arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION), LOCATE
            )
            return
        }
        if (!places.allProviders.contains(LocationManager.GPS_PROVIDER) ||
            !places.isProviderEnabled(LocationManager.GPS_PROVIDER)
        ) return result.error("off", null, null)
        if (!searching) {
            places.requestLocationUpdates(LocationManager.GPS_PROVIDER, 2000L, 0f, listener, mainLooper)
            searching = true
        }
        val l = fix ?: return result.success(null)
        val none = Double.NaN
        result.success(
            listOf(
                l.latitude, l.longitude,
                if (l.hasAltitude()) l.altitude else none,
                if (l.hasSpeed()) l.speed.toDouble() else none,
                if (l.hasBearing()) l.bearing.toDouble() else none
            )
        )
    }

    /** What the phone itself remembers of the last ten minutes. Nothing is searched, asked or sent. */
    private fun lastPlace(): List<Double>? {
        if (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) return null
        val now = android.os.SystemClock.elapsedRealtimeNanos()
        val l = places.allProviders.mapNotNull {
            try {
                places.getLastKnownLocation(it)
            } catch (e: Exception) {
                null
            }
        }.filter { now - it.elapsedRealtimeNanos < 600_000_000_000L && (!it.hasAccuracy() || it.accuracy < 2000f) }
            .minByOrNull { (if (it.hasAccuracy()) it.accuracy else 1000f) + (now - it.elapsedRealtimeNanos) / 1e9f * 5 }
            ?: return emptyList()
        return listOf(l.latitude, l.longitude, if (l.hasAltitude()) l.altitude else Double.NaN)
    }

    private fun locateStop() {
        if (searching) places.removeUpdates(listener)
        searching = false
        fix = null
    }

    override fun onStop() {
        locateStop()
        sounds?.stop()
        sky?.close()
        super.onStop()
    }

    override fun onRequestPermissionsResult(code: Int, names: Array<out String>, given: IntArray) {
        super.onRequestPermissionsResult(code, names, given)
        if (code == PHOTO) {
            val (call, r) = askingPhoto ?: return
            askingPhoto = null
            if (checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) handle(call, r)
            else r.success(null)
            return
        }
        if (code == SKY) {
            val s = askingSky ?: return
            askingSky = null
            if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
                return s.error("denied", null, null)
            }
            try {
                sky!!.open(s)
            } catch (e: Exception) {
                s.error("failed", null, null)
            }
            return
        }
        if (code != LOCATE) return
        val r = asking ?: return
        asking = null
        if (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED) locate(r)
        else r.error("denied", null, null)
    }

    /**
     * Hands an update to Android, which checks that it carries the same signature as this app and asks
     * the user before installing.
     */
    private fun install(apk: File) {
        val pi = packageManager.packageInstaller
        val p = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        p.setAppPackageName(packageName)
        pi.openSession(pi.createSession(p)).use { s ->
            s.openWrite("app", 0, apk.length()).use { out ->
                apk.inputStream().use { it.copyTo(out) }
                s.fsync(out)
            }
            val back = PendingIntent.getActivity(
                this, 2, Intent(this, MainActivity::class.java).setAction(INSTALL)
                    .setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
            )
            s.commit(back.intentSender)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == Intent.ACTION_SEND || intent.action == Intent.ACTION_SEND_MULTIPLE) setIntent(intent)
        if (intent.action != INSTALL) return
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            @Suppress("DEPRECATION")
            val ask = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
            if (ask != null) startActivity(ask)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(code: Int, status: Int, data: Intent?) {
        if (code == PHOTO) {
            val r = photo ?: return
            photo = null
            val f = Shelf.file(this, Shelf.PHOTO)
            r.success(if (status == Activity.RESULT_OK && f.length() in 1..40_000_000) f.readBytes() else null)
            f.delete()
            return
        }
        if (code != SAVE) {
            @Suppress("DEPRECATION")
            super.onActivityResult(code, status, data)
            return
        }
        val (result, text) = saving ?: return
        saving = null
        val uri = data?.data
        if (status != Activity.RESULT_OK || uri == null) {
            result.success(false)
            return
        }
        try {
            contentResolver.openOutputStream(uri, "wt")!!.use { it.write(text.toByteArray()) }
            result.success(true)
        } catch (e: Exception) {
            result.error("failed", e.javaClass.simpleName, null)
        }
    }

    private companion object {
        const val SAVE = 41
        const val LOCATE = 42
        const val PHOTO = 43
        const val SKY = 44
        const val TAKEN = "safe_travels.taken"
        const val INSTALL = "today.knowingjesus.safe_travels.INSTALL"
    }
}
