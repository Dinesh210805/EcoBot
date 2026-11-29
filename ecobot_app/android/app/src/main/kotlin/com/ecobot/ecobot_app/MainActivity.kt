package com.ecobot.ecobot_app

import android.os.Handler
import android.os.Looper
import android.util.Log
import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.Engine
import com.google.ai.edge.litertlm.EngineConfig
import com.google.ai.edge.litertlm.InputData
import com.google.ai.edge.litertlm.SessionConfig
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.ecobot.ecobot_app/litertlm"
    private var engine: Engine? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "loadModel" -> {
                        val path = call.argument<String>("path")
                        if (path == null) {
                            result.error("INVALID_ARG", "path is required", null)
                            return@setMethodCallHandler
                        }
                        Thread {
                            try {
                                engine?.close()
                                val config = EngineConfig(
                                    modelPath = path,
                                    backend = Backend.CPU(),
                                )
                                val e = Engine(config)
                                e.initialize()
                                engine = e
                                Log.i(TAG, "Model loaded: $path")
                                mainHandler.post { result.success(true) }
                            } catch (e: Exception) {
                                Log.e(TAG, "loadModel failed", e)
                                mainHandler.post { result.error("LOAD_FAILED", e.message, null) }
                            }
                        }.start()
                    }

                    "runInference" -> {
                        val prompt = call.argument<String>("prompt")
                        if (prompt == null) {
                            result.error("INVALID_ARG", "prompt is required", null)
                            return@setMethodCallHandler
                        }
                        val e = engine
                        if (e == null) {
                            result.error("NOT_LOADED", "Model not loaded. Call loadModel first.", null)
                            return@setMethodCallHandler
                        }
                        Thread {
                            try {
                                val session = e.createSession(SessionConfig())
                                val response = session.generateContent(listOf(InputData.Text(prompt)))
                                session.close()
                                mainHandler.post { result.success(response) }
                            } catch (e: Exception) {
                                Log.e(TAG, "runInference failed", e)
                                mainHandler.post { result.error("INFERENCE_FAILED", e.message, null) }
                            }
                        }.start()
                    }

                    "unloadModel" -> {
                        try {
                            engine?.close()
                        } catch (_: Exception) { }
                        engine = null
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        try {
            engine?.close()
        } catch (_: Exception) { }
        engine = null
        super.onDestroy()
    }

    companion object {
        private const val TAG = "EcoBotLiteRT"
    }
}
