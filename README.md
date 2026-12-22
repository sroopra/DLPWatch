# DLP Watch

[![Build and release](https://github.com/sroopra/DLPWatch/actions/workflows/release.yml/badge.svg?branch=main)](https://github.com/sroopra/DLPWatch/actions/workflows/release.yml)

DLP Watch is an independent macOS menu bar app that alerts you to new high-confidence findings in Microsoft's local data loss prevention (DLP) records. It reads a compatible store on your Mac, keeps the first scan quiet and shows only a count in banners.

**[Download the latest release](https://github.com/sroopra/DLPWatch/releases/latest)** · [Install on another Mac](#install-on-another-mac) · [Browse the Swift source](Sources/) · [Build from source](docs/RELEASING.md)

<p>
  <img src="docs/findings.png" width="360" alt="Unread findings sorted by marker date with confidence scores in light mode">
  <img src="docs/settings.png" width="360" alt="Manual refresh and oldest Seen date selected in dark mode">
</p>

*Both previews use synthetic examples.*

## Install on another Mac

You can install DLP Watch for free without an Apple Developer account. It runs on Apple silicon and Intel Macs with macOS 14 or later. Each Mac needs its own readable, compatible Microsoft DLP store for monitoring. DLP Watch does not install or configure Microsoft DLP.

1. **Get both files.** Under **Assets** on the [latest release](https://github.com/sroopra/DLPWatch/releases/latest), download the DMG and its matching `.sha256` file. For v1.1, the direct links are [DLPWatch-1.1.dmg](https://github.com/sroopra/DLPWatch/releases/download/v1.1/DLPWatch-1.1.dmg) and [DLPWatch-1.1.dmg.sha256](https://github.com/sroopra/DLPWatch/releases/download/v1.1/DLPWatch-1.1.dmg.sha256).
2. **Verify the download.** Save both files in the same folder. In Terminal, go to that folder (for example, run `cd ~/Downloads`) and use the checksum command from the release notes. For v1.1, run `shasum -a 256 -c DLPWatch-1.1.dmg.sha256`. Continue only if it prints `DLPWatch-1.1.dmg: OK`.
3. **Install the app.** Quit any running copy. Open the DMG, drag **DLPWatch** to **Applications**, then eject the disk image.
4. **Open the app.** In Finder, go to **Applications** and double-click **DLPWatch**. Look for the shield in the menu bar. If macOS blocks the first launch, see below.

To try an alert, click the shield and choose **Settings → Test banner**. The banner disappears after eight seconds. Launch DLP Watch again after restarting or signing back in. It installs no login item.

### If macOS can't verify DLPWatch

The free v1.1 build uses an ad hoc signature and has no Apple notarization. Only use **Open Anyway** if you trust the source, the checksum passed and your organization's policy allows it. **Stop** if macOS detects malware or says the app is damaged or will harm your Mac.

1. After trying to open **DLPWatch** from **Applications**, dismiss the verification warning.
2. Open **Apple menu → System Settings → Privacy & Security**. Scroll down to **Security**.
3. Find the message about **DLPWatch** and click **Open Anyway**. Authenticate if prompted, then confirm **Open** or **Open Anyway**. macOS remembers this exception for the app.

The button appears for about an hour after a blocked launch. If that time has passed, try opening the app again. On a managed Mac, IT may restrict this option. If it's unavailable, contact IT. See [Apple's guidance on opening apps safely](https://support.apple.com/en-us/102445).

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

DLP Watch reads the system-wide database at `/Library/Application Support/Microsoft/DLP/store/xattr_sysdata.db`. It opens the database read-only and does not search other locations. Monitoring works only if the signed-in user can read the store and the records use a compatible format. Microsoft can change this format.

**On a shared Mac**, DLP Watch does not filter findings by file owner. If the store contains records for multiple accounts, a user with read access may see other users' filenames, paths and detection labels. Each account keeps its own unread status, observation times and preferences.

The app does not open the listed documents, read the clipboard, change DLP settings or send data over the network. It saves hashed file and detector identifiers, counts, unread flags and observation times in `~/Library/Application Support/DLPWatch/watch-v1.json`. It keeps filenames, paths, detection labels and matched text out of that file. Settings use macOS user defaults. Keep the menu closed when sharing your screen if filenames are sensitive. Even the count-only banner may be visible during screen sharing.

For a one-time read-only check, run the installed executable with `--check`. This prints totals without saving state or showing alerts.

```sh
/Applications/DLPWatch.app/Contents/MacOS/DLPWatch --check
```

To build from source, run `./build.sh` with a recent Swift toolchain and macOS SDK. The tests use temporary synthetic data and work without Microsoft DLP. See the [build and release guide](docs/RELEASING.md) to create the disk image or configure GitHub Actions.

## Reporting a problem

[Issues](https://github.com/sroopra/DLPWatch/issues) are public. Include your macOS version, DLP Watch version and steps to reproduce the problem using made-up examples. Keep real filenames, paths, findings, screenshots of live data, databases and watch history out of reports.

## License

DLP Watch is available under the [MIT License](LICENSE).
