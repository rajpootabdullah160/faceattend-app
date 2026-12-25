package edu.faceattend.classroom

import ai.onnxruntime.OnnxJavaType
import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtException
import ai.onnxruntime.OrtSession
import android.content.Context
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Runs the packaged face networks on this device. Used by one thread at a time. */
class FaceModels(private val context: Context) {
    private val environment by lazy { OrtEnvironment.getEnvironment().apply { setTelemetry(false) } }
    private val sessions = HashMap<String, Pair<Boolean, OrtSession>>()

    /** The compatible path avoids the optimised XNNPACK kernels. */
    fun load(name: String, compatible: Boolean) {
        require(name.matches(Regex("[a-z0-9_]+")))
        val current = sessions[name]
        if (current != null && current.first == compatible) return
        val bytes = context.assets.open("flutter_assets/assets/models/$name.onnx").use { it.readBytes() }
        val next = try {
            open(bytes, optimised = !compatible)
        } catch (e: OrtException) {
            if (compatible) throw e
            open(bytes, optimised = false)
        }
        sessions.put(name, compatible to next)?.second?.close()
    }

    private fun open(bytes: ByteArray, optimised: Boolean): OrtSession {
        val threads = Runtime.getRuntime().availableProcessors().coerceIn(1, 4)
        return OrtSession.SessionOptions().use { options ->
            if (optimised) {
                options.addConfigEntry("session.intra_op.allow_spinning", "0")
                options.addXnnpack(mapOf("intra_op_num_threads" to threads.toString()))
                options.setIntraOpNumThreads(1)
            } else {
                options.setIntraOpNumThreads(threads)
            }
            environment.createSession(bytes, options)
        }
    }

    /** [images] holds RGB bytes for a batch shaped N, height, width, 3. */
    fun run(name: String, images: ByteArray, shape: List<Int>): Map<String, FloatArray> {
        val buffer = ByteBuffer.allocateDirect(images.size).order(ByteOrder.nativeOrder())
        buffer.put(images).rewind()
        val dimensions = LongArray(shape.size) { shape[it].toLong() }
        OnnxTensor.createTensor(environment, buffer, dimensions, OnnxJavaType.UINT8).use { input ->
            sessions.getValue(name).second.run(mapOf("image" to input)).use { outputs ->
                return outputs.associate { (key, value) ->
                    val floats = (value as OnnxTensor).floatBuffer
                    key to FloatArray(floats.remaining()).also(floats::get)
                }
            }
        }
    }

    fun close() {
        sessions.values.forEach { it.second.close() }
        sessions.clear()
    }
}
