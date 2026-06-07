package pt.isel.ami.echolens

import android.graphics.SurfaceTexture
import android.media.MediaRecorder
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLSurface
import android.opengl.GLES31
import android.os.Handler
import android.os.HandlerThread
import io.flutter.view.TextureRegistry
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * GL renderer: loads GLSL ES 3.10 fragment source, renders to a SurfaceTexture
 * for display. Optionally records the same render to a MediaRecorder surface
 * for smooth 30fps effects video with no CPU/GPU readback.
 *
 * UBO (binding = 2, std140): time, amplitude, beat, bass, mid, treble, resolution(vec2)
 */
class GlShaderRenderer(private val entry: TextureRegistry.SurfaceTextureEntry) {

    val textureId: Long = entry.id()

    // EGL/GL state — only touched on GL thread
    private var eglDisplay: EGLDisplay = EGL14.EGL_NO_DISPLAY
    private var eglContext: EGLContext = EGL14.EGL_NO_CONTEXT
    private var eglSurface: EGLSurface = EGL14.EGL_NO_SURFACE
    private var eglConfig: EGLConfig? = null   // saved for recorder surface creation
    private var program: Int = 0
    private var uboId: Int = 0

    // Recording — only touched on GL thread
    private var mediaRecorder: MediaRecorder? = null
    private var recordEglSurface: EGLSurface = EGL14.EGL_NO_SURFACE

    // UBO layout (std140): float×6 + vec2 = 8 floats = 32 bytes
    private val uboBuffer: ByteBuffer = ByteBuffer
        .allocateDirect(32)
        .order(ByteOrder.nativeOrder())

    @Volatile var amplitude: Float = 0f
    @Volatile var bass:      Float = 0f
    @Volatile var mid:       Float = 0f
    @Volatile var treble:    Float = 0f
    @Volatile var beat:      Float = 0f

    private var width:   Int  = 0
    private var height:  Int  = 0
    private var startMs: Long = 0L

    @Volatile private var running = false

    private val thread = HandlerThread("GlShaderRenderer").also { it.start() }
    private val handler = Handler(thread.looper)

    // ── Vertex shader — fullscreen quad, no attributes ────────────────────────

    private val vertSrc = """
        #version 310 es
        const vec2 VERTS[4] = vec2[4](
            vec2(-1.0, -1.0), vec2(1.0, -1.0),
            vec2(-1.0,  1.0), vec2(1.0,  1.0)
        );
        void main() { gl_Position = vec4(VERTS[gl_VertexID], 0.0, 1.0); }
    """.trimIndent()

    // ── Public API ────────────────────────────────────────────────────────────

    fun initialize(w: Int, h: Int, fragSrc: String) {
        width  = w
        height = h
        handler.post {
            entry.surfaceTexture().setDefaultBufferSize(w, h)
            setupEgl(entry.surfaceTexture())
            buildProgram(fragSrc)
            setupUbo()
            startMs = System.currentTimeMillis()
            running = true
            scheduleFrame()
        }
    }

    /**
     * Start recording the shader output to [outputPath] at 30fps.
     * Uses a second EGL surface on the same GL context — no CPU readback.
     */
    fun startRecording(outputPath: String) {
        handler.post {
            val cfg = eglConfig ?: run {
                android.util.Log.e("GlShaderRenderer", "startRecording: renderer not initialised yet")
                return@post
            }
            try {
                val mr = MediaRecorder()
                mr.setVideoSource(MediaRecorder.VideoSource.SURFACE)
                mr.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                mr.setVideoEncoder(MediaRecorder.VideoEncoder.H264)
                mr.setVideoSize(width, height)
                mr.setVideoFrameRate(30)
                mr.setVideoEncodingBitRate(3_000_000)
                mr.setOutputFile(outputPath)
                mr.prepare()

                // Try with the existing RGBA config first.
                var recSurf = EGL14.eglCreateWindowSurface(
                    eglDisplay, cfg, mr.surface, intArrayOf(EGL14.EGL_NONE), 0
                )

                // If RGBA config is rejected by the MediaRecorder surface, fall back to RGB.
                if (recSurf == EGL14.EGL_NO_SURFACE) {
                    android.util.Log.w("GlShaderRenderer", "RGBA config rejected (${EGL14.eglGetError()}), trying RGB")
                    val rgbAttribs = intArrayOf(
                        EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8, EGL14.EGL_BLUE_SIZE, 8,
                        EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
                        EGL14.EGL_NONE
                    )
                    val rgbCfgs = arrayOfNulls<EGLConfig>(1)
                    val rgbN = IntArray(1)
                    EGL14.eglChooseConfig(eglDisplay, rgbAttribs, 0, rgbCfgs, 0, 1, rgbN, 0)
                    if (rgbN[0] > 0) {
                        recSurf = EGL14.eglCreateWindowSurface(
                            eglDisplay, rgbCfgs[0]!!, mr.surface, intArrayOf(EGL14.EGL_NONE), 0
                        )
                    }
                }

                if (recSurf == EGL14.EGL_NO_SURFACE) {
                    android.util.Log.e("GlShaderRenderer", "Cannot create recorder EGL surface (${EGL14.eglGetError()})")
                    mr.release()
                    return@post
                }

                recordEglSurface = recSurf
                mr.start()
                mediaRecorder = mr
                android.util.Log.i("GlShaderRenderer", "Recording started → $outputPath")
            } catch (e: Exception) {
                android.util.Log.e("GlShaderRenderer", "startRecording failed: ${e.message}")
            }
        }
    }

    /** Stop recording and release resources. Idempotent. */
    fun stopRecording() {
        handler.post {
            val mr = mediaRecorder ?: return@post
            mediaRecorder = null

            if (recordEglSurface != EGL14.EGL_NO_SURFACE) {
                EGL14.eglDestroySurface(eglDisplay, recordEglSurface)
                recordEglSurface = EGL14.EGL_NO_SURFACE
                // Return current to display surface
                EGL14.eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext)
            }

            try { mr.stop() } catch (_: RuntimeException) {}
            mr.release()
        }
    }

    fun dispose() {
        running = false
        handler.post {
            mediaRecorder?.let { mr ->
                try { mr.stop() } catch (_: RuntimeException) {}
                mr.release()
                mediaRecorder = null
            }
            if (recordEglSurface != EGL14.EGL_NO_SURFACE) {
                EGL14.eglDestroySurface(eglDisplay, recordEglSurface)
                recordEglSurface = EGL14.EGL_NO_SURFACE
            }
            if (uboId != 0) GLES31.glDeleteBuffers(1, intArrayOf(uboId), 0)
            if (program != 0) GLES31.glDeleteProgram(program)
            teardownEgl()
            thread.quitSafely()
        }
        entry.release()
    }

    // ── EGL ───────────────────────────────────────────────────────────────────

    private fun setupEgl(surface: SurfaceTexture) {
        eglDisplay = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        EGL14.eglInitialize(eglDisplay, null, 0, null, 0)

        val attribs = intArrayOf(
            EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8,
            EGL14.EGL_BLUE_SIZE, 8, EGL14.EGL_ALPHA_SIZE, 8,
            EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
            EGL14.EGL_NONE
        )
        val configs = arrayOfNulls<EGLConfig>(1)
        val num = IntArray(1)
        EGL14.eglChooseConfig(eglDisplay, attribs, 0, configs, 0, 1, num, 0)
        eglConfig = configs[0]

        val ctxAttribs = intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 3, EGL14.EGL_NONE)
        eglContext = EGL14.eglCreateContext(
            eglDisplay, configs[0]!!, EGL14.EGL_NO_CONTEXT, ctxAttribs, 0
        )
        eglSurface = EGL14.eglCreateWindowSurface(
            eglDisplay, configs[0]!!, surface, intArrayOf(EGL14.EGL_NONE), 0
        )
        EGL14.eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext)
        GLES31.glViewport(0, 0, width, height)
        GLES31.glEnable(GLES31.GL_BLEND)
        GLES31.glBlendFunc(GLES31.GL_SRC_ALPHA, GLES31.GL_ONE_MINUS_SRC_ALPHA)
    }

    private fun teardownEgl() {
        if (eglSurface != EGL14.EGL_NO_SURFACE)
            EGL14.eglDestroySurface(eglDisplay, eglSurface)
        if (eglContext != EGL14.EGL_NO_CONTEXT)
            EGL14.eglDestroyContext(eglDisplay, eglContext)
        if (eglDisplay != EGL14.EGL_NO_DISPLAY)
            EGL14.eglTerminate(eglDisplay)
    }

    // ── Shader program ────────────────────────────────────────────────────────

    private fun buildProgram(fragSrc: String) {
        val vert = compileGlsl(GLES31.GL_VERTEX_SHADER, vertSrc)
        val frag = try {
            compileGlsl(GLES31.GL_FRAGMENT_SHADER, fragSrc)
        } catch (e: RuntimeException) {
            android.util.Log.e("GlShaderRenderer", "Frag compile failed, using fallback: ${e.message}")
            compileGlsl(GLES31.GL_FRAGMENT_SHADER, fallbackFragSrc)
        }

        program = GLES31.glCreateProgram()
        GLES31.glAttachShader(program, vert)
        GLES31.glAttachShader(program, frag)
        GLES31.glLinkProgram(program)

        val status = IntArray(1)
        GLES31.glGetProgramiv(program, GLES31.GL_LINK_STATUS, status, 0)
        if (status[0] == GLES31.GL_FALSE) {
            val log = GLES31.glGetProgramInfoLog(program)
            android.util.Log.e("GlShaderRenderer", "Link failed, using fallback: $log")
            GLES31.glDeleteProgram(program)
            val fallbackFrag = compileGlsl(GLES31.GL_FRAGMENT_SHADER, fallbackFragSrc)
            program = GLES31.glCreateProgram()
            GLES31.glAttachShader(program, vert)
            GLES31.glAttachShader(program, fallbackFrag)
            GLES31.glLinkProgram(program)
            GLES31.glDeleteShader(fallbackFrag)
        }

        GLES31.glDeleteShader(vert)
        GLES31.glDeleteShader(frag)
    }

    private fun compileGlsl(type: Int, src: String): Int {
        val shader = GLES31.glCreateShader(type)
        GLES31.glShaderSource(shader, src)
        GLES31.glCompileShader(shader)
        val status = IntArray(1)
        GLES31.glGetShaderiv(shader, GLES31.GL_COMPILE_STATUS, status, 0)
        if (status[0] == GLES31.GL_FALSE) {
            val log = GLES31.glGetShaderInfoLog(shader)
            GLES31.glDeleteShader(shader)
            throw RuntimeException("GLSL compile failed:\n$log")
        }
        return shader
    }

    private val fallbackFragSrc = """
        #version 310 es
        precision mediump float;
        layout(std140, binding = 2) uniform Uniforms {
            float u_time; float u_amplitude; float u_beat;
            float u_bass; float u_mid; float u_treble; vec2 u_resolution;
        };
        layout(location = 0) out vec4 fragColor;
        void main() { fragColor = vec4(vec3(u_amplitude), 0.6); }
    """.trimIndent()

    // ── UBO ───────────────────────────────────────────────────────────────────

    private fun setupUbo() {
        val ids = IntArray(1)
        GLES31.glGenBuffers(1, ids, 0)
        uboId = ids[0]
        GLES31.glBindBuffer(GLES31.GL_UNIFORM_BUFFER, uboId)
        GLES31.glBufferData(GLES31.GL_UNIFORM_BUFFER, 32, null, GLES31.GL_DYNAMIC_DRAW)
        GLES31.glBindBufferBase(GLES31.GL_UNIFORM_BUFFER, 2, uboId)
    }

    private fun updateUbo(time: Float) {
        uboBuffer.clear()
        uboBuffer.putFloat(time)
        uboBuffer.putFloat(amplitude)
        uboBuffer.putFloat(beat)
        uboBuffer.putFloat(bass)
        uboBuffer.putFloat(mid)
        uboBuffer.putFloat(treble)
        uboBuffer.putFloat(width.toFloat())
        uboBuffer.putFloat(height.toFloat())
        uboBuffer.flip()
        GLES31.glBindBuffer(GLES31.GL_UNIFORM_BUFFER, uboId)
        GLES31.glBufferSubData(GLES31.GL_UNIFORM_BUFFER, 0, 32, uboBuffer)
    }

    // ── Render loop ───────────────────────────────────────────────────────────

    private fun scheduleFrame() {
        if (!running) return
        handler.postDelayed({ renderFrame(); scheduleFrame() }, 16L)
    }

    private fun renderFrame() {
        val t = (System.currentTimeMillis() - startMs) / 1000f
        updateUbo(t)

        // ── Display surface (transparent clear — camera shows through in Flutter) ──
        EGL14.eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext)
        GLES31.glClearColor(0f, 0f, 0f, 0f)
        GLES31.glClear(GLES31.GL_COLOR_BUFFER_BIT)
        GLES31.glUseProgram(program)
        GLES31.glDrawArrays(GLES31.GL_TRIANGLE_STRIP, 0, 4)
        EGL14.eglSwapBuffers(eglDisplay, eglSurface)

        // ── Recorder surface (opaque black clear — for screen-blend composite) ──
        val recSurf = recordEglSurface
        if (recSurf != EGL14.EGL_NO_SURFACE) {
            EGL14.eglMakeCurrent(eglDisplay, recSurf, recSurf, eglContext)
            GLES31.glClearColor(0f, 0f, 0f, 1f)   // opaque black: "transparent" areas = black
            GLES31.glClear(GLES31.GL_COLOR_BUFFER_BIT)
            GLES31.glUseProgram(program)
            GLES31.glDrawArrays(GLES31.GL_TRIANGLE_STRIP, 0, 4)
            EGL14.eglSwapBuffers(eglDisplay, recSurf)
            // Return current surface to display for next frame
            EGL14.eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext)
        }
    }
}
