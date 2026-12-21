# DLP Watch

[![Build and release](https://github.com/sroopra/DLPWatch/actions/workflows/release.yml/badge.svg?branch=main)](https://github.com/sroopra/DLPWatch/actions/workflows/release.yml)

DLP Watch is a macOS menu bar app that alerts you to new high-confidence findings in Microsoft's local DLP records. It reads a compatible store on this Mac, keeps the first scan quiet and shows only a count in banners.

[Download the latest release](https://github.com/sroopra/DLPWatch/releases/latest) · [Build and release guide](docs/RELEASING.md)

<p>
  <img src="docs/findings.png" width="360" alt="Unread findings sorted by marker date with confidence scores in light mode">
  <img src="docs/settings.png" width="360" alt="Manual refresh and oldest Seen date selected in dark mode">
</p>

*Both previews use synthetic examples.*

## Install on another Mac

- Use an Apple silicon or Intel Mac running macOS 14 or later. Each Mac needs its own readable, compatible Microsoft DLP store. DLP Watch does not install or configure Microsoft DLP.
- Download the DMG and its matching `.sha256` file from [Releases](https://github.com/sroopra/DLPWatch/releases). This repository is private. People without repository access need both files delivered through an approved channel.
- **Check the signing status in the release notes.** macOS may block an ad hoc build. For managed devices, follow your organization's policy. See [Apple's guidance for safely opening apps](https://support.apple.com/en-us/102445).

1. To verify the v1.1 download, open Terminal in the folder containing both files and run `shasum -a 256 -c DLPWatch-1.1.dmg.sha256`. Check for `OK`.
2. Quit any running copy. Open the DMG, drag **DLPWatch** to **Applications** and eject the disk image.
3. Launch **DLPWatch** from Applications. Look for its shield in the menu bar. Launch it again after restarting or signing back in. It installs no login item.
4. Choose **Settings → Test banner** to try an alert without creating a finding. The banner disappears after eight seconds.

## Review findings

- **Unread** shows new or changed findings. **All high** shows every current finding with a confidence score of 76–100. The bar under each filename shows the score out of 100. A blue dot marks unread findings.
- Filter by filename, recorded path or detection type. Expand a row to see its recorded path, unique match count and timestamps. DLP Watch never opens the file.
- Use the date menu beside the filter to sort newest or oldest first. **Marker** is Microsoft's recorded time. **Seen** is when DLP Watch noticed a qualifying change. Initial findings have no Seen time. Times display in your local time zone and missing dates sort last. The default is newest marker first.
- **Mark all read** clears all unread flags, including filtered results. **Settings → Quit DLP Watch** stops monitoring.

## Control the refresh rate

Choose **Settings → Refresh interval** or click the clock in the footer. The choices are 30 seconds (default), 1 minute, 5 minutes, 15 minutes, 30 minutes, 1 hour and Manual. Both the interval and the date order are saved.

Automatic mode checks on launch, on wake and at the selected interval. At five minutes there are 12 scheduled checks per hour instead of 120. **Manual** disables all automatic checks, including launch and wake. Use **Check now** (⌘R) in either findings tab whenever you want an immediate check. A warning triangle indicates a failed check. The app keeps the previous successful results.

## What triggers an alert

The first successful check records a baseline silently. A new qualifying file and detector pair, a return to high confidence or a rise in the unique match count triggers a banner. A rename alone normally keeps the same file identity. Replacing a file may give it a new identity.

Only current findings appear. Longer intervals reduce load and can miss brief changes. Changes that leave the same file identity, detector and unique count can go unnoticed. Classifiers can produce false positives. This independent utility cannot confirm whether a company alert was generated, sent or viewed.

## Local data and verification

DLP Watch opens `/Library/Application Support/Microsoft/DLP/store/xattr_sysdata.db` read-only. Microsoft can change this format. The app does not open the listed documents, read the clipboard, change DLP settings or send data over the network.

The app saves hashed file and detector identifiers, counts, unread flags and observation times in `~/Library/Application Support/DLPWatch/watch-v1.json`. It keeps filenames, paths, detection labels and matched text out of that file. Settings use macOS user defaults. Keep the menu closed when sharing your screen if filenames are sensitive. Even the count-only banner may be visible during screen sharing.

For a one-time read-only check, run the installed executable with `--check`. This prints totals without saving state or showing alerts.

```sh
/Applications/DLPWatch.app/Contents/MacOS/DLPWatch --check
```

To build from source, run `./build.sh` with a recent Swift toolchain and macOS SDK. The tests use temporary synthetic data and work without Microsoft DLP. See the [build and release guide](docs/RELEASING.md) to create the disk image or configure GitHub Actions.
