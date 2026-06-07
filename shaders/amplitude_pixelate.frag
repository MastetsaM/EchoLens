#version 310 es
// EchoLens — Amplitude Pixelate
// Draws a pixelated grid overlay whose block size grows with amplitude.
// At silence: fully transparent (camera shows through).
// At max: large opaque colour blocks.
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
    // Squared curve: effect is gentle at low levels, aggressive at high.
    float t = u_amplitude * u_amplitude;

    // Block size: 4px → 64px.
    float blockSize = mix(4.0, 64.0, t);

    // Position of this pixel within its block, normalised 0-1.
    vec2 blockPos = mod(gl_FragCoord.xy, blockSize) / blockSize;

    // Use block-snapped UV to derive a stable hue per block.
    vec2 blockOrigin = floor(gl_FragCoord.xy / blockSize) / (u_resolution / blockSize);
    float hue = fract(blockOrigin.x * 0.37 + blockOrigin.y * 0.61 + u_time * 0.1);

    // Simple HSV→RGB approximation for a vivid block colour.
    vec3 rgb = clamp(abs(mod(hue * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);

    // Edge highlight: draw slightly brighter at block boundary.
    float edge = step(0.92, max(blockPos.x, blockPos.y));
    rgb = mix(rgb, vec3(1.0), edge * 0.3);

    // Alpha: fully transparent at silence, fully opaque at max amplitude.
    fragColor = vec4(rgb, t * 0.85);
}
