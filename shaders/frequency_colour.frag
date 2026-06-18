#version 310 es
// EchoLens — Frequency Colour
// Source of truth for assets/shaders/frequency_colour.frag (loaded at runtime).
// Bass → red, mid → green, treble → blue, over a slow ambient hue so the
// overlay is always faintly visible (0.2 baseline alpha) and clearly responds
// when sound rises. Keep this file in sync with the asset copy.
precision mediump float;

layout(std140, binding = 2) uniform Uniforms {
    float u_time;
    float u_amplitude;
    float u_beat;
    float u_bass;
    float u_mid;
    float u_treble;
    vec2  u_resolution;
};

layout(location = 0) out vec4 fragColor;

vec3 hueToRgb(float h) {
    return clamp(
        abs(mod(h * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0,
        0.0, 1.0
    );
}

void main() {
    // Ambient: slow hue rotation — always running, proves the shader is alive.
    float ambientHue = fract(u_time * 0.06);
    vec3 ambientColor = hueToRgb(ambientHue) * 0.6;

    // Sound-reactive: bass→red, mid→green, treble→blue.
    float total = u_bass + u_mid + u_treble + 0.001;
    vec3 soundColor = vec3(u_bass / total, u_mid / total, u_treble / total);

    float beat = u_beat * 0.5;

    // Blend: ambient at silence, sound-reactive when loud.
    vec3 color = mix(ambientColor, soundColor, u_amplitude) + beat;

    // Alpha: 0.2 baseline (always visible) + up to 0.7 with sound.
    float alpha = 0.2 + u_amplitude * 0.6 + beat;

    fragColor = vec4(color, clamp(alpha, 0.0, 0.95));
}
