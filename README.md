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
Connection. Enter the gateway's `/connection` WebSocket address and your
credential, then tap Connect. A real phone needs a gateway address it can
reach. The credential is kept in the phone's Keychain. More in
[backend connection details](docs/NESSA_BACKEND.md).

## Nessa Cloud sign-in and privacy

To pair without a code, tap Sign in with Nessa on the pairing screen. The
phone lists the Macs signed in to the same Nessa account; with one, it
connects on its own. Scan code instead still pairs with the orb.

- Signing in puts this phone on your account's device list in Nessa Cloud:
  its name, that it is a phone, its public keys, and when it signed in and was
  last used, to the hour. A computer also puts there where it is reached, signed
  by that computer, so your phone can find it.
- Settings, Nessa account shows whose account it is and every device on the
  list. You can remove another device there. When this phone is removed on
  another device, or not used for 90 days, it says so and asks you to sign in
  again.
- The first connection to a Mac always needs approval on that Mac. Check
  that the fingerprint on the phone matches the one the Mac shows.
- The device list holds no messages or other content.
- The phone keeps its keys and its sign-in in its Keychain, on this device
  only. Signing out, or removing a device, does not unpair a Mac.

How the screens follow the account is in
[Sign in to Nessa on the phone](docs/state/services/connection/cloud-account.md).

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
