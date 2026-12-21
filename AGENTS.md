# DLP Watch development

- `Sources/Monitor.swift` reads local classification markers and compares snapshots. `Sources/WatchModel.swift` schedules checks. `Sources/Preferences.swift` handles date ordering and preferences. `Sources/Dashboard.swift` contains the popover and `Sources/main.swift` owns the status item, banner and read-only check.
- Run `./build.sh` on a Mac with a recent Swift toolchain and the macOS SDK. It runs the synthetic tests in `Tests/`, then builds and signs a universal `DLPWatch.app`. Use a separate checkout if the app in the project folder is running.
- `./package.sh` builds in a temporary directory, verifies the mounted DMG and generates the distribution files in `dist/`. See `docs/RELEASING.md` for the signing and release workflow.
- AppKit and the macOS SDK are required for a full build. If the environment lacks them, report which tests could not run.
- Use synthetic fixtures for tests. Keep real databases, logs, filenames and notification state out of version control and diagnostic output.
- Preserve read-only access to the Microsoft store, the quiet initial baseline and count-only banners. Avoid opening any document referenced by a marker.
