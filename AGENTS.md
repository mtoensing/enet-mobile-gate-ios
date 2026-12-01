# eNet Mobile Gate iOS

- Native SwiftUI app with a separate Swift package for protocol code, matching
  the simple dashboard/settings structure of Router Monitor.
- Public repository: never commit private installation addresses, credentials,
  signing keys, certificates, profiles or local test logs.
- Push completed changes directly to main; ignore .DS_Store.
- Use GitHub Actions for release version bumps and TestFlight uploads.
- CI for pull requests uses GitHub-hosted runners and has no signing secrets.
- Signing and TestFlight jobs run only by workflow_dispatch from main.
- Keep signing material under RUNNER_TEMP; always clean up keychains and files.
- Tests use simulated gateways. Live verification is read-only unless the user
  explicitly asks for a particular physical action. Never retry control commands.
- Unknown gateway states remain unknown. Do not invent motion or stop support.
