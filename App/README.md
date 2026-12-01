# Harmony app

The SwiftUI app for iOS and macOS, a pure SwiftPM package on `HarmonyClient`
(`../Core`). Data reaches it only through KwiftDB sync over QUIC; sign-in is
the device's Alight Account, whose access token is the connection's
credential (see `../docs/DATA.md`, Sign-in).

- `Sources/HarmonyApp` is the library with the views and app logic.
  `App/` holds the root, `Shell/` the sliding sidebar, `Conversations/` the
  sidebar rows, `Chat/` the conversation, `Composer/` and `ModelPicker/` the
  input, `Settings/` the settings and `Auth/` sign-in.
- `Sources/Harmony` is the executable with the `@main` app.
- `xtool.yml` is xtool's manifest for the iOS build.

Build with `harmony-server build mac` and `harmony-server build ios`; both
build the `Harmony` product. The server to dial is a device setting
(Settings > Server), seeded from `HARMONY_SYNC_HOST`, `HARMONY_SYNC_PORT` and
`HARMONY_SYNC_TRUST` when the app starts from a shell.
