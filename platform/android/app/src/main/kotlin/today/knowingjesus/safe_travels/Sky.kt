// SPDX-FileCopyrightText: 2026 The KJT team, Knowing Jesus Today
// SPDX-License-Identifier: GPL-2.0-or-later

package today.knowingjesus.safe_travels

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.graphics.SurfaceTexture
import android.hardware.GeomagneticField
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.util.Size
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry

/**
 * The page "Sky view": how the phone is held, and what its camera sees. The picture goes to the
 * screen and nowhere else: no photo and no film is made, and no other part of the app gets it.
 */
class Sky(private val a: Activity, private val textures: TextureRegistry) : EventChannel.StreamHandler, SensorEventListener {
    private val sensors = a.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private var out: EventChannel.EventSink? = null
    private var sure = 3f

    /** How far the picture on the screen is turned from the way the phone was built. */
    @Suppress("DEPRECATION")
    private fun rotation(): Int = a.windowManager.defaultDisplay.rotation * 90

    override fun onListen(args: Any?, sink: EventChannel.EventSink) {
        val s = sensors.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
            ?: sensors.getDefaultSensor(Sensor.TYPE_GEOMAGNETIC_ROTATION_VECTOR)
        if (s == null) return sink.endOfStream()
        out = sink
        sensors.registerListener(this, s, SensorManager.SENSOR_DELAY_GAME)
        sensors.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD)
            ?.let { sensors.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL) }
    }

    override fun onCancel(args: Any?) {
        sensors.unregisterListener(this)
        out = null
    }

    override fun onSensorChanged(e: SensorEvent) {
        if (e.sensor.type == Sensor.TYPE_MAGNETIC_FIELD) return
        val m = FloatArray(9)
        // Some phones send a fifth number that older versions of Android refuse.
        SensorManager.getRotationMatrixFromVector(m, e.values.copyOf(minOf(4, e.values.size)))
        val r = FloatArray(9)
        when (rotation()) {
            90 -> SensorManager.remapCoordinateSystem(m, SensorManager.AXIS_Y, SensorManager.AXIS_MINUS_X, r)
            180 -> SensorManager.remapCoordinateSystem(m, SensorManager.AXIS_MINUS_X, SensorManager.AXIS_MINUS_Y, r)
            270 -> SensorManager.remapCoordinateSystem(m, SensorManager.AXIS_MINUS_Y, SensorManager.AXIS_X, r)
            else -> m.copyInto(r)
        }
        // The fifth number, where a phone gives it, is how far north may be off.
        val off = if (e.values.size > 4 && e.values[4] > 0f) Math.toDegrees(e.values[4].toDouble()) else -1.0
        out?.success(DoubleArray(11) { if (it < 9) r[it].toDouble() else if (it == 9) sure.toDouble() else off })
    }

    override fun onAccuracyChanged(s: Sensor, how: Int) {
        if (s.type == Sensor.TYPE_MAGNETIC_FIELD) sure = how.toFloat()
    }

    /** From the compass needle to true north, worked out on the phone. */
    fun north(lat: Double, lon: Double): Double =
        GeomagneticField(lat.toFloat(), lon.toFloat(), 0f, System.currentTimeMillis()).declination.toDouble()

    private var camera: CameraDevice? = null
    private var picture: TextureRegistry.SurfaceProducer? = null

    @SuppressLint("MissingPermission")
    fun open(result: MethodChannel.Result) {
        close()
        val m = a.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        val id = m.cameraIdList.firstOrNull {
            m.getCameraCharacteristics(it).get(CameraCharacteristics.LENS_FACING) == CameraCharacteristics.LENS_FACING_BACK
        } ?: return result.error("none", null, null)
        val c = m.getCameraCharacteristics(id)
        val all = c.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)!!.getOutputSizes(SurfaceTexture::class.java)
        val fit = all.filter { it.width <= 1920 && it.height <= 1440 }.ifEmpty { all.toList() }
        val wide = fit.filter { it.width * 9 == it.height * 16 }.ifEmpty { fit }
        val size: Size = wide.maxByOrNull { it.width * it.height }!!
        val chip = c.get(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE)
        val lens = c.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)?.firstOrNull()
        // How many points of the picture one lens length is: tells the angle of view.
        val focal = if (chip == null || lens == null || chip.width <= 0f) size.width * 0.8
        else maxOf(lens / chip.width * size.width, lens / chip.height * size.height).toDouble()
        val turn = ((c.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90) - rotation() + 360) % 360
        val p = textures.createSurfaceProducer()
        picture = p
        p.setSize(size.width, size.height)
        var told = false
        fun fail() {
            close()
            if (!told) result.error("failed", null, null)
            told = true
        }
        m.openCamera(id, object : CameraDevice.StateCallback() {
            override fun onOpened(d: CameraDevice) {
                if (picture !== p) return d.close()
                camera = d
                try {
                    val s = p.surface
                    val r = d.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW)
                    r.addTarget(s)
                    // A picture that is cut and moved to look calm would no longer fit the sky.
                    r.set(CaptureRequest.CONTROL_VIDEO_STABILIZATION_MODE, CaptureRequest.CONTROL_VIDEO_STABILIZATION_MODE_OFF)
                    r.set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE)
                    @Suppress("DEPRECATION")
                    d.createCaptureSession(listOf(s), object : CameraCaptureSession.StateCallback() {
                        override fun onConfigured(x: CameraCaptureSession) {
                            if (camera !== d) return
                            try {
                                x.setRepeatingRequest(r.build(), null, null)
                            } catch (e: Exception) {
                                return fail()
                            }
                            if (!told) result.success(
                                mapOf(
                                    "id" to p.id(), "w" to size.width, "h" to size.height, "focal" to focal,
                                    "turn" to turn, "upright" to p.handlesCropAndRotation()
                                )
                            )
                            told = true
                        }

                        override fun onConfigureFailed(x: CameraCaptureSession) = fail()
                    }, null)
                } catch (e: Exception) {
                    fail()
                }
            }

            override fun onDisconnected(d: CameraDevice) = fail()
            override fun onError(d: CameraDevice, why: Int) = fail()
        }, null)
    }

    fun close() {
        camera?.close()
        camera = null
        picture?.release()
        picture = null
    }
}
