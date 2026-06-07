#version 310 es
// EchoLens — Frequency Colour
// Outputs a coloured transparent glow on top of the camera feed.
// Bass → red, mid → green, treble → blue.
// Alpha scales with amplitude so the overlay fades to invisible at silence.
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
    // Normalise band proportions so they always sum to 1.
    float total = u_bass + u_mid + u_treble + 0.001;
    float r = u_bass   / total;
    float g = u_mid    / total;
    float b = u_treble / total;

    // Beat flash: briefly boost brightness on onset.
    float flash = u_beat * 0.4;

    // Alpha grows with amplitude so the overlay is invisible at silence.
    float alpha = u_amplitude * 0.75 + flash;

    fragColor = vec4(r + flash, g + flash, b + flash, clamp(alpha, 0.0, 1.0));
}
