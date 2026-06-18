#version 310 es
// EchoLens — Amplitude Pixelate
// Source of truth for assets/shaders/amplitude_pixelate.frag (loaded at runtime).
// Draws a coloured grid whose block size grows with amplitude. A 0.2 baseline
// alpha keeps the grid faintly visible at silence; it fills in as sound rises.
// Keep this file in sync with the asset copy.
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

void main() {
    // Block size: 8px at silence → 80px at max amplitude.
    float blockSize = mix(8.0, 80.0, u_amplitude);

    vec2 blockPos = mod(gl_FragCoord.xy, blockSize) / blockSize;

    // Hue: slow time drift + stable per-block position.
    vec2 blockOrigin =
        floor(gl_FragCoord.xy / blockSize) / (u_resolution / blockSize);
    float hue = fract(
        blockOrigin.x * 0.37 + blockOrigin.y * 0.61 + u_time * 0.04
    );

    vec3 rgb = clamp(
        abs(mod(hue * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0,
        0.0, 1.0
    );

    // Edge highlight at block boundary.
    float edge = step(0.92, max(blockPos.x, blockPos.y));
    rgb = mix(rgb, vec3(1.0), edge * 0.3);

    // Alpha: 0.2 baseline (grid always visible) + amplitude-driven fill.
    float alpha = 0.2 + u_amplitude * 0.7;

    fragColor = vec4(rgb, clamp(alpha, 0.0, 0.95));
}
