# DLP Watch development

- `Sources/Monitor.swift` reads local classification markers and compares snapshots. `Sources/main.swift` contains the menu bar UI, banner and read-only check.
- Run `./build.sh` on an Apple silicon Mac with a recent Swift toolchain and the macOS SDK. It runs `Tests/main.swift` against a temporary synthetic database, then builds and signs `DLPWatch.app`. Use a separate checkout if the app in the project folder is running.
- AppKit and the macOS SDK are required for a full build. If the environment lacks them, report which tests could not run.
- Use synthetic fixtures for tests. Keep real databases, logs, filenames and notification state out of version control and diagnostic output.
- Preserve read-only access to the Microsoft store, the quiet initial baseline and count-only banners. Avoid opening any document referenced by a marker.
