package pt.isel.ami.echolens

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val channel = "pt.isel.ami.echolens/shader_renderer"
    private var renderer: GlShaderRenderer? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val textures = flutterEngine.renderer

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "initialize" -> {
                        val w         = call.argument<Int>("width")  ?: 1080
                        val h         = call.argument<Int>("height") ?: 1920
                        val assetPath = call.argument<String>("assetPath") ?: ""

                        // Flutter assets live under flutter_assets/ in the APK
                        val fragSrc = try {
                            applicationContext.assets
                                .open("flutter_assets/$assetPath")
                                .bufferedReader().readText()
                        } catch (e: Exception) {
                            result.error("ASSET_NOT_FOUND", "Cannot open $assetPath: ${e.message}", null)
                            return@setMethodCallHandler
                        }

                        renderer?.dispose()

                        val entry = textures.createSurfaceTexture()
                        val r = GlShaderRenderer(entry)
                        renderer = r
                        r.initialize(w, h, fragSrc)
                        result.success(r.textureId)
                    }
                    "setSoundFrame" -> {
                        val r = renderer
                        if (r != null) {
                            r.amplitude = (call.argument<Double>("amplitude") ?: 0.0).toFloat()
                            r.bass      = (call.argument<Double>("bass")      ?: 0.0).toFloat()
                            r.mid       = (call.argument<Double>("mid")       ?: 0.0).toFloat()
                            r.treble    = (call.argument<Double>("treble")    ?: 0.0).toFloat()
                            r.beat      = (call.argument<Double>("beat")      ?: 0.0).toFloat()
                        }
                        result.success(null)
                    }
                    "startRecording" -> {
                        val outputPath = call.argument<String>("outputPath") ?: ""
                        renderer?.startRecording(outputPath)
                        result.success(null)
                    }
                    "stopRecording" -> {
                        renderer?.stopRecording()
                        result.success(null)
                    }
                    "dispose" -> {
                        renderer?.dispose()
                        renderer = null
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
