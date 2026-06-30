# EchoLens

A Flutter app that overlays real-time, sound-reactive visual effects onto a live camera feed.

## Requirements

- Flutter 3.35.3 or later
- Android device (API 24+) — camera and microphone are unreliable on emulators

## Run

```bash
flutter pub get
flutter run
```

To build a release APK:

```bash
flutter build apk --release
```

## Permissions

The app requires camera and microphone access. On first launch, grant both when prompted. If denied, use the "Open Settings" button to enable them.

## Features

- Live camera feed with a sound-reactive effect overlay, driven by real-time
  audio analysis (amplitude, bass/mid/treble bands, and beat detection)
- Three effects, chosen from a bottom-sheet selector:
  - **Frequency Colour** — full-screen tint driven by the frequency bands
  - **Amplitude Pixelate** — pixelation grid that pulses with loudness
  - **Pixel Sort** — sorts the camera image by brightness, tinted by sound
    (the only effect that uses both the microphone *and* the camera image)
- Capture photos with the effect baked in — preview before saving
- Record video up to 30 seconds with the effect baked in
- Gallery to browse, view full-screen, and delete saved media
- Settings: sound sensitivity, smoothing, haptics, max recording duration
- Sound level bar showing mic input in real time
- Haptic feedback and a one-time photosensitivity warning on first launch
