# TestFlight setup

This app is separate from Router Monitor:

- Display name: **eNet Remote**
- Bundle ID: **de.toensing.enetmobilegate**
- Team: **5A44SB6CV6**
- App Store provisioning profile: **eNet Remote CI App Store**
- GitHub repository: **mtoensing/enet-mobile-gate-ios**

Create the iOS app record in App Store Connect before the first upload. Apple
requires this in the website; the public REST API cannot create app records.
Use SKU `enet-mobile-gate-ios`, the bundle ID above and German as primary locale.

The TestFlight workflow uses the GitHub environment `testflight`. Configure its
secrets (or repository secrets with the same names):

| Secret | Value |
| --- | --- |
| APP_STORE_CONNECT_API_KEY_ID | Apple API key ID |
| APP_STORE_CONNECT_ISSUER_ID | Apple API issuer ID |
| APP_STORE_CONNECT_API_PRIVATE_KEY | Complete .p8 file contents |
| IOS_DISTRIBUTION_CERTIFICATE_BASE64 | Base64-encoded distribution identity (.p12) |
| IOS_DISTRIBUTION_CERTIFICATE_PASSWORD | Password protecting that .p12 |

Never commit these values or send them in issues. Reusing the account's existing
Apple Distribution certificate does not change Router Monitor; the new app gets
its own bundle and profile. The profile helper only creates/reuses the profile
for this bundle and never revokes existing certificates or other app profiles.

Only dispatch signed uploads from trusted `main`. Public pull requests use hosted
runners with no signing secrets. Signed jobs do not use `pull_request_target` or
self-hosted runners. Downloaded signing material lives under `RUNNER_TEMP` and
is cleaned up in an `always()` step.

Dispatch **Upload to TestFlight** after the app record and secrets are present.
Build numbers are generated from the workflow run number (starting at 101).
The workflow verifies Apple processing. The configured internal group
“Internal Testers” automatically receives all builds. Initial internal tester
selection is performed in App Store Connect; it is not an invitation to external
testers. An external testing group may require Apple's beta review. Creating the app record and uploading a build does not submit an App
Store release for review.

## Initial setup verification

A development iPhone build and an App Store distribution archive/export have
been built successfully with this bundle ID. The app record is available at
https://appstoreconnect.apple.com/apps/6841670770. Distribution signing secrets and a dedicated App Manager API key are installed
in the TestFlight environment. API access and app-specific profile creation have
been verified. A completed upload is only established when the workflow reports
successful Apple processing.

## Verified upload

On 2026-12-02, the **Upload to TestFlight** workflow successfully uploaded and
verified **1.0.2 (103)**. Apple processing is `VALID`; internal testing is
`IN_BETA_TESTING` and the build is assigned to the internal group.
Temporary signing material cleanup completed successfully.

This upload uses Xcode 27.1 and the archived `DTSDKName` was verified as
`iphoneos27.1`, addressing ITMS-90725 reported for the previous 1.0.1 (102)
SDK 26.5 build. All workflows require Xcode 27+/iOS 27+, and upload checks the
actual archive before sending it to Apple. The deployment target remains iOS 17.

Release workflow: https://github.com/mtoensing/enet-mobile-gate-ios/actions/runs/46826511934
Upload workflow: https://github.com/mtoensing/enet-mobile-gate-ios/actions/runs/46826798462
CI verification: https://github.com/mtoensing/enet-mobile-gate-ios/actions/runs/46826943937

## Typography icon update — 2026-12-04

Version **1.0.4 (105)** includes the approved navy typography-only app icon.
Release tests and simulator build passed. The signed upload workflow confirmed
successful Apple processing (`VALID`) and removed temporary signing material.
The existing internal group is configured to receive builds automatically.

Release workflow: https://github.com/mtoensing/enet-mobile-gate-ios/actions/runs/47354120031
Upload workflow: https://github.com/mtoensing/enet-mobile-gate-ios/actions/runs/47354533696

## eNet Remote Pro

Use two non-consumable in-app purchases for App Store Connect app 6841670770:

| Product | Product ID | Price |
| --- | --- | --- |
| 7-day Trial | `de.toensing.enetmobilegate.trial7` | Free |
| eNet Remote Pro | `de.toensing.enetmobilegate.pro` | €4.99 in Germany |

The trial starts when the user confirms the free StoreKit purchase. The app
uses the verified original transaction date to compute the end of the trial.
Users can restore purchases under **Einstellungen → eNet Remote Pro**. After
expiry, groups and hidden-channel preferences remain stored. Groups become
available again and hidden-channel preferences take effect on purchase.

The Xcode Run scheme uses `App/Premium.storekit` for local tests. TestFlight
uses Apple's sandbox and the App Store Connect products. For review without
a gateway, open **Einstellungen → Demo ohne Gateway**. This mode uses example
actors and cannot issue device commands. Use **Einstellungen → eNet Remote
Pro** to test activation and restoration before opening the demo. Attach the
review screenshot to both in-app purchases and submit them with the iOS build.
