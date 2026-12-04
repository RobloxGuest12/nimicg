# Nimicg

**Gesture-based control surface for Apple's stock Camera app on iOS 9.**

Nimicg replaces the graphical controls of the stock Camera application
(bundle id `com.apple.camera`) — shutter button, mode selector, thumbnail strip,
etc. — with UIKit gesture recognizers.

## Features

- **Single tap** on the camera preview → takes a photo
- **Double tap** on the camera preview → flips between the front and rear camera
- **Long press** on the camera preview → starts video recording
- **Long press release** → stops video recording

The camera preview itself is rendered edge-to-edge and fills the screen; all
stock graphical controls are hidden once the tweak is installed.

## How it works

- The tweak is implemented as a MobileSubstrate tweak (`Tweak.x`) that installs
  UIKit `UITapGestureRecognizer` / `UILongPressGestureRecognizer` objects into the
  camera preview via a custom `UIGestureRecognizerDelegate`.
- Capture, recording and camera-flip actions are performed through the
  AVFoundation capture objects owned by the stock Camera process
  (`AVCaptureSession`, `AVCapturePhotoOutput`, `AVCaptureMovieFileOutput`), i.e.
  the original camera engine is reused rather than reimplemented.

## Compatibility

- iOS 9.x (built against the iPhoneOS 9.3 SDK)
- Device architecture: arm64 (iPhone 6s / iPhone 7 class devices)

## Requirements

- Rootless jailbreak with MobileSubstrate
- iOS 9.x

## Building from Source

This project uses [Theos](https://theos.dev/).

```bash
./build.sh
```

or manually:

```bash
make clean package
```

The generated Debian package will be placed in the `packages/` directory.

## Implementation notes / known uncertainties

The stock Camera app does not expose its internals through public headers, and
some of the classes and selectors involved are private. To stay within the
"do not invent private names" constraint, all private/uncertain lookups are
resolved at runtime and guarded:

- The camera view controller class is resolved with `NSClassFromString` from a
  list of documented-by-community candidates (`AVCamViewController`, falling back
  to `CCCameraController` / `CAMCameraController`), each only used if the class
  actually exists at runtime.
- All private/uncertain selectors (capture session accessor, photo settings
  factory, recording control, input swap) are resolved with `NSSelectorFromString`
  and checked with `respondsToSelector:` before being invoked; every code path
  bails out gracefully when a lookup fails, so a misidentified name can never
  crash the Camera process.
- The photo capture delegate callbacks and the `AVCapturePhotoSettings` factory
  are invoked via runtime-resolved selectors because the exact delegate method
  signatures differ across iOS versions; where a required callback is not
  implemented by the runtime the capture simply does not complete (no crash).

Because the camera behavior could not be exercised on hardware in this Linux
build environment, a small number of runtime details (e.g. whether the
`AVCapturePhotoSettings` factory selector is exposed by the running iOS 9.3
runtime, and action/delegate callback timing) are best-effort and should be
validated on a real device.

---

Made by **RobloxGuest12**.
