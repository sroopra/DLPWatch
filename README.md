# DLP Watch

DLP Watch alerts you when Microsoft's local DLP records show a new high-confidence file finding. It works on an Apple silicon Mac with macOS 14 or later and a readable, compatible Microsoft DLP store. This is an independent utility, locally signed and without Apple notarization.

## Getting started

Download [DLPWatch.zip from the v1.0 release](https://github.com/sroopra/DLPWatch/releases/download/v1.0/DLPWatch.zip) and unzip it to get the app, source and tests together.

If you're working from a Git checkout, run `./build.sh` in the repository root on an Apple silicon Mac. The script runs the synthetic tests and builds `DLPWatch.app` locally. The tests work without a Microsoft DLP installation.

## Using the app

1. Double-click `DLPWatch.app` in Finder. The app runs in the menu bar. Open it again after restarting or signing back in. It installs no login item.
2. Click the shield and choose **Test banner** to try an alert without creating a finding. The banner disappears after eight seconds. Real alerts show only a count, which may be visible during screen sharing.
3. Open **Unread** for new findings or **All high** for all current findings. Each row shows the filename, detection type and confidence score. Click a row for the full recorded path, unique match count and marker time. **Seen** is when DLP Watch noticed a change.
4. **Mark all read** clears the unread badge, including filtered results. **Quit** stops monitoring.

## What triggers an alert

The first successful check quietly records the current findings. The app checks again about every 30 seconds while running and on wake. It groups findings by file identity and detector. A score of 76 through 100 qualifies as high. A new qualifying pair, a return to high confidence or a rise in the unique match count triggers a banner. A rename alone normally keeps the same file identity.

Only current findings appear. A short-lived event can disappear between checks. Changes that leave the same file identity, detector and unique count can go unnoticed. Replacing a file may give it a new identity. A score describes a classifier match and can be a false positive. This app cannot confirm whether a company alert was generated, sent or viewed.

## Data and limits

The app opens `/Library/Application Support/Microsoft/DLP/store/xattr_sysdata.db` read-only. It uses the file classification records observed on this Mac. Microsoft can change this format. A warning triangle indicates a failed check. The app keeps the previous successful results and retries automatically.

The app does not open the listed documents, read the clipboard, change DLP settings or send data over the network. It saves hashed file and detector identifiers, counts, unread flags and observation times in `~/Library/Application Support/DLPWatch/watch-v1.json`. Filenames, paths, detection labels and matched text are excluded from that file. Keep the menu closed when sharing your screen if filenames are sensitive.

## Verification and source

From the extracted DLPWatch folder, run this command to print totals without saving state or showing alerts.

```sh
./DLPWatch.app/Contents/MacOS/DLPWatch --check
```

To rebuild from source, use a fresh copy of the folder and a recent Swift toolchain with the macOS SDK. The build script runs tests against a temporary synthetic SQLite database and builds a locally signed app in that copy.

```sh
./build.sh
```
