# mobile_scanner on ZXing

F-Droid only takes free software, and the real `mobile_scanner` reads barcodes
with Google's proprietary ML Kit. This package has the same name and offers the
part of its API that the app uses, on [`flutter_zxing`](https://pub.dev/packages/flutter_zxing)
(MIT) and [ZXing-C++](https://github.com/zxing-cpp/zxing-cpp) (Apache-2.0).

**Only the F-Droid build uses it.** The Play Store and App Store builds keep the
real plugin and never see `flutter_zxing`. The F-Droid recipe switches with

```sh
cp packages/mobile_scanner_zxing/fdroid_overrides.yaml pubspec_overrides.yaml
flutter pub get
```

which works without a change in `lib/`. It compiles C++, so the recipe needs an
NDK and CMake.

When a screen starts to use more of `mobile_scanner`, add it here too:
`just check_fdroid_scanner`, which CI runs, compiles the app against this
package and fails if something is missing.

What differs from ML Kit:

- It looks for EAN-13, EAN-8, UPC-A, UPC-E and QR codes only.
- A UPC-E comes back as the 12-digit UPC-A it stands for.
- It reads damaged, blurred or small codes less often.
