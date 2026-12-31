# LibreOfficeKit Android runtime (arm64-v8a)

This directory vendors the native runtime used by Saber's offline DOCX → PDF
conversion on Android. It is extracted at build time by `android/app/build.gradle.kts`
into the APK's `jniLibs` and `assets` inputs.

- `lokit-arm64.zip`: LibreOfficeKit/NSS native libraries for `arm64-v8a`.
- `lokit-assets.zip`: LibreOffice `unpack`, `share`, and `program` runtime assets.

## Source and license

- LibreOfficeKit binaries: [gurecn/LibreOffice-android](https://github.com/gurecn/LibreOffice-android)
  v1.0, as packaged by [donalaaaaaaa/OpenConvert](https://github.com/donalaaaaaaa/OpenConvert).
  LibreOffice is licensed under the Mozilla Public License 2.0 (MPL-2.0).
- JNI bindings in `android/app/src/main/java/org/libreoffice/kit/` are from
  LibreOffice/OpenConvert and carry the MPL-2.0 header.

LibreOffice source code: https://www.libreoffice.org/download/download-libreoffice/

## Notes

- Only `arm64-v8a` libraries are bundled. Other Android ABIs fall back to the
  existing plain-text DOCX import with a user-facing warning.
- `libsqlite3.so` is intentionally excluded from the LibreOffice bundle; the app
  already ships SQLite through `sqlite3_flutter_libs`, which LibreOfficeKit loads
  through `System.loadLibrary("sqlite3")`.
- The native library is compressed in the APK and extracted at install time
  (`jniLibs.useLegacyPackaging = true`). Budget roughly 65 MB for the download
  and roughly 180 MB more for installed native libraries.
