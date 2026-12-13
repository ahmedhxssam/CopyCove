# Signing CopyCove for distribution

The public GitHub workflow builds an ad hoc signed app, verifies both architectures and attests the DMG and ZIP. Its checksums identify each download. The GitHub attestation links that file to the workflow. Neither check provides Apple notarization.

## Create a separate notarized ZIP

Use a trusted Mac with Xcode, a **Developer ID Application** certificate and its private key in Keychain. This path is for the maintainer. Users installing CopyCove do not need developer credentials.

1. With a clean checkout of the release commit, run `swift test` and confirm the version in `VERSION`.
2. Follow [Apple's credential setup](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow) to create a local profile using `xcrun notarytool store-credentials CopyCove`. Enter secrets only into Apple's prompts. Do not commit credentials or paste them into a GitHub issue.
3. Use `security find-identity -v -p codesigning` to find the Developer ID Application signing identity. Set its exact name or certificate hash in place of the placeholder below.

```sh
export COPYCOVE_IDENTITY="Developer ID Application: Your Name (TEAMID)"
export COPYCOVE_PROFILE="CopyCove"
bash scripts/package.sh notarized
```

The explicit `notarized` command sends the signed universal app to Apple. It requires Hardened Runtime, a secure timestamp, an accepted submission, successful stapling and local Gatekeeper assessment. It then archives the stapled app and computes its hash. If the command fails, stop. Check the submission ID with `xcrun notarytool log SUBMISSION_ID --keychain-profile CopyCove` if available.

4. After a successful run, verify the new archive in a clean directory and test a browser download on a separate Mac.

```sh
cd dist
shasum -a 256 -c CopyCove-notarized.zip.sha256
testdir="$(mktemp -d)"
ditto -x -k CopyCove-notarized.zip "$testdir"
codesign --verify --strict --verbose=2 "$testdir/CopyCove.app"
xcrun stapler validate "$testdir/CopyCove.app"
spctl --assess --type execute --verbose "$testdir/CopyCove.app"
```

The maintainer command does not publish files or replace automated release assets. Distribute the separate ZIP only with its own checksum and clear labeling. Do not reuse GitHub attestations from the ad hoc build. A Developer ID disk image needs its own distribution and notarization process.

[Apple notarization overview](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) · [Packaging Mac software](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution) · [GitHub build provenance](https://docs.github.com/en/actions/how-tos/secure-your-work/use-artifact-attestations/use-artifact-attestations)
