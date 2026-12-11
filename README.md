# Nessa for iPhone

The Nessa app for iPhone (iOS 18+), written in SwiftUI. It connects to a Nessa
gateway so you can follow your agents from your phone: open chats, start new
ones, send text, photos and files, and answer the permission questions your
agents ask.

## Run it

Open `App/Nessa.xcodeproj`, pick the `Nessa` scheme, and run it on an iPhone
simulator.

Debug builds start with made-up chats so you can try the app without a
gateway. To use a real gateway in Debug, set `NESSA_MODE=live` in the scheme's
environment. Release builds always use the real gateway.

## Connect to a gateway

In the app, open Settings (the disc at the bottom of the sidebar), then
Connection. Enter the gateway's `/session` WebSocket address and your
credential, then tap Connect. A real phone needs a gateway address it can
reach. The credential is kept in the phone's Keychain. More in
[backend connection details](docs/NESSA_BACKEND.md).

## Nessa Cloud sign-in and privacy

To pair without a code, tap Sign in with Nessa on the pairing screen. The
phone lists the Macs signed in to the same Nessa account; with one, it
connects on its own. Scan code instead still pairs with the orb.

- Signing in stores your Nessa account id and a list of your devices (name,
  platform, public keys and relay address) in Nessa's device directory, so
  your phone can find your Mac.
- The directory is encrypted at rest (AES-GCM), and account ids in it are
  hashed with HMAC.
- The first connection to a Mac always needs approval on that Mac. Check
  that the fingerprint on the phone matches the one the Mac shows.
- Deleting your Nessa account removes its directory entries.
- No messages or other content go through the directory.
- The phone keeps its sign-in in its Keychain, on this device only.
  Signing out (Settings, Nessa account) does not unpair your Mac.

## Check your changes

```sh
./scripts/verify.sh       # architecture and design-system rules, build, tests
xcodebuild -project App/Nessa.xcodeproj -scheme Nessa \
  -destination 'generic/platform=iOS Simulator' ARCHS=arm64 CODE_SIGN_IDENTITY=- build
```

Simulator builds need ad hoc signing to use the Keychain. An unsigned build
compiles, but saving the credential fails with `errSecMissingEntitlement`.

## What is not done yet

Audio attachments, push notifications, agent questions, loading a full long
transcript, and testing on a physical phone.

## How the code is laid out

`App/Nessa/NessaApp.swift` starts the app and
`Sources/NessaFeatures/Composition/NessaDependencies.swift` wires it together.
Screens get their data through view models and never build network or storage
code themselves. Under `Sources/NessaFeatures/`:

- `Domain/`: chats, attachments and their rules.
- `Application/`: use cases and the interfaces (ports) they need.
- `Infrastructure/`: the gateway connection, uploads, Keychain, and the mock
  data used in Debug.
- `Composition/`: picks live or mock adapters.
- `Presentation/`: screens, view models and controls.

`Sources/NessaDesignSystem/` holds colors, shapes and glass effects.

## Learn more

- [Details](docs/DETAILS.md): current behavior, attachments, reactions,
  connection settings and the phone file stress test.
- [State atlas](docs/state/README.md): screens, connection, delivery recovery
  and saved history, with [what is verified](docs/state/verification.md).
- [Sync plan](docs/sync/PLAN.md) and the
  [sync verification runner](verification/sync/README.md).
- [Coding standard](CODINGSTANDARD.md) and [AGENTS.md](AGENTS.md).

## License

The source is [MIT](LICENSE). The bundled native client has its own
[MIT license](Vendor/NessaNative/LICENSE). Old football club logos in Git
history are third-party marks, not covered by either license, and are no
longer in the current checkout.
