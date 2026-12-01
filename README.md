# eNet Remote for iOS

[![Build and test](https://github.com/mtoensing/enet-mobile-gate-ios/actions/workflows/build.yml/badge.svg)](https://github.com/mtoensing/enet-mobile-gate-ios/actions/workflows/build.yml)

A small native SwiftUI app for the **older Jung/Gira eNet Mobile Gate**.
Find a gateway on your Wi-Fi network and control its existing actuators directly,
without Home Assistant, ioBroker, an account or a cloud service. The newer eNet
Smart Home Server is not supported.

The app follows the two-tab dashboard/settings structure of Router Monitor.
It is an independent community project, not an official Gira/Jung application.

## Features

- Find gateways using read-only TCP project requests on the current Wi-Fi subnet.
- Connect by IP address or hostname and remember the verified gateway.
- Switch sockets on/off, dim lights, open/close covers and set their position.
- Enable gateway scenes explicitly; scene activation asks for confirmation.
- Disable individual channels in the app to hide them and stop polling them.
- Read states every 15 seconds while the app is in the foreground.
- Preserve unknown gateway states; never automatically repeat a control command.

For large networks, discovery searches the phone's current /24 only (up to 254
addresses). This avoids the additional multicast entitlement needed by the old
UDP-broadcast discovery method. Manual IP entry works across routed networks
when TCP port 9050 is reachable. No stop/slat command or actuator pairing is
implemented because a reliable command has not been established.

## Build and run

Requires Xcode with the iOS 17 SDK or newer. Open `eNetRemote.xcodeproj`, select
**eNet Remote**, select your development team and an iPhone/iPad or simulator,
then run. The app asks for Local Network permission on first connection.

On an iPhone connected to the same Wi-Fi as the gateway:

1. Open **Einstellungen** and tap **Gateway im WLAN suchen**, or enter the IP.
2. Select the found gateway and connect.
3. Open **Aktoren** and deliberately select the desired control.

Cover positions use 100% = open. Inversion is enabled by default (eNet 0% = open)
and can be changed in settings. Check the physical direction in a supervised
first movement. Command acknowledgement is not proof of completed movement.

## Tests

```sh
swift test
scripts/build-ios.sh
```

The protocol library is a separate Swift package in `Sources/ENetKit`, including
TCP frame buffering, bounded connections, discovery and commands. Tests cover
fragmented/coalesced JSON, numeric/string fields, invalid controls and subnet
bounds. A read-only development probe is available:

```sh
swift run enet-probe <gateway-ip> [port]
```

Do not put real gateway addresses or private installation exports into commits.
The simulator accepts `--demo` to show explicitly labelled sample data and never
connects to a real gateway in that mode.

## GitHub Actions

- **Build and test** runs tests and builds an unsigned simulator app on hosted
  macOS runners. This also runs for pull requests; no signing secrets are used.
- **Release new version** is dispatched manually on `main`. It increments the
  semantic version/build metadata, runs checks, commits the version, and creates
  a GitHub Release with a simulator artifact.
- **Upload to TestFlight** is dispatched manually on `main`. It imports temporary
  signing material, creates/reuses an app-specific provisioning profile,
  archives/uploads and waits for Apple build processing. Signing files and
  temporary keychains are removed even if a step fails.

The simulator artifact cannot be installed on a physical iPhone. Use TestFlight
or a development build from Xcode for that.

See [TestFlight setup](docs/TESTFLIGHT.md). No workflow submits an app for App
Store review or makes it publicly available on TestFlight automatically.

## Privacy and security

Settings are stored locally in the app's preferences. No telemetry or analytics
is collected. The old gateway protocol is unencrypted and has no authentication;
use it on a trusted local network or VPN, without exposing port 9050 publicly.
The app does not open ports or change router configuration.

The project uses the Mobile Gate protocol also implemented in
[stoffel7/ioBroker.enet](https://github.com/stoffel7/ioBroker.enet) and
[the Home Assistant integration](https://github.com/mtoensing/ha-enet-mobile-gate).
Protocol behavior is independently implemented in Swift. The app icon is
original artwork; Gira and eNet trademarks remain with their owners.

## License

[MIT](LICENSE).
