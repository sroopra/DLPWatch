# Building and releasing DLP Watch

## Local builds

Use a Mac with a recent Swift toolchain and macOS SDK that can target macOS 14 for both Apple silicon and Intel. Full Xcode is needed for Apple's notary tools. No third-party dependencies or live DLP installation are required.

- `./build.sh` runs the synthetic tests on the host architecture, compiles both CPU slices and signs a universal `DLPWatch.app` locally. Set `DLPWATCH_BUILD_DIR` to an empty output directory to avoid replacing a running checkout build.
- `./package.sh` runs that build in a fresh temporary directory. It packages only the new app and an Applications shortcut, mounts the DMG read-only, verifies the link, signature, architectures and resources, and writes the image and SHA-256 file under `dist/`.
- Run `(cd dist && shasum -a 256 -c DLPWatch-1.1.dmg.sha256)` for the v1.1 checksum. The checksum detects corruption. Validate the source of the download separately.

The default output uses an ad hoc signature and has no Apple notarization. For a local Developer ID release, set both `DLPWATCH_SIGN_IDENTITY` to your Developer ID Application identity and `DLPWATCH_NOTARY_PROFILE` to an existing `xcrun notarytool` keychain profile. You can set `DLPWATCH_KEYCHAIN_PATH` for a dedicated keychain. Then run `./package.sh`. Keep credentials outside the checkout.

## GitHub Actions

[Build and release](../.github/workflows/release.yml) runs on branch pushes, pull requests, manual dispatches and pushes of tags beginning with `v`. The macOS job builds and verifies the DMG and uploads it with the checksum as a 14-day Actions artifact. Branch, PR and ordinary manual builds use ad hoc signing.

A matching version tag push also triggers a separate publish job. This job verifies the checksum and tag commit and publishes the two files to [GitHub Releases](https://github.com/sroopra/DLPWatch/releases). It has repository contents write permission. The build job has read permission.

Share the [latest release](https://github.com/sroopra/DLPWatch/releases/latest) for the DMG, its checksum and the matching source archives. Release files and Actions logs are public. Use synthetic fixtures and keep live DLP records, filenames, local state and signing credentials out of build output.

1. Update `CFBundleShortVersionString` and increment `CFBundleVersion` in `Info.plist`. Refresh the versioned examples in the documentation.
2. Run `./package.sh`, review the changes and get the branch and main builds green.
3. Tag the tested commit on main. For example, for version 1.2 run `git tag -a v1.2 -m "DLP Watch 1.2"` followed by `git push origin refs/tags/v1.2`. A mismatched tag fails the build.
4. Verify the published release's signing notice. Download both files, check the hash and test a clean installation before wider distribution.

If publication failed before a release was created, run **Build and release** from **main** and enter the existing tag in **release_tag**. This uses the current workflow to rebuild the original tagged source and publish it. The tag must point to a commit on main and match the app version. Leave the field empty for a test build. An existing release will not be overwritten.

## Optional Apple notarization

Limit creation of release tags to trusted maintainers. In **Settings → Secrets and variables → Actions**, add all five repository secrets to enable Developer ID signing on release tags.

| Secret | Value |
| --- | --- |
| `APPLE_CERTIFICATE_BASE64` | Base64-encoded password-protected .p12 containing one Developer ID Application identity and its private key |
| `APPLE_CERTIFICATE_PASSWORD` | Export password for the .p12 |
| `APPLE_ID` | Apple account used for notarization |
| `APPLE_TEAM_ID` | Developer team identifier |
| `APPLE_APP_SPECIFIC_PASSWORD` | App-specific password for that Apple account |

Set the Actions **variable** `DLPWATCH_REQUIRE_SIGNING` to `true` to block ad hoc releases. With the variable unset or false and no signing secrets, the workflow publishes an explicitly labeled ad hoc release. Partial credentials or a failed signing or notarization attempt stop the release.

The tag job imports the identity into a temporary keychain, signs the app and DMG, submits the DMG to Apple and staples and validates the ticket before publishing. See [Apple's notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) and [GitHub's signing guide](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications).
