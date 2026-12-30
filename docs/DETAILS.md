# Nessa for iPhone: details

The detailed notes behind the [README](../README.md): what the app does today,
how it is built, and what is left.

## Current behavior

Open conversations from a project, Agents or a channel, start a conversation on the gateway's
default agent, send text, receive live list and thread updates, and answer pending
permission reviews with the exact offered options. A chat's view lists each waiting review
by its key alone; the phone reads what each one asks with `reviews.read`
once per review (`WaitingDetails`) and names that key in its answer.
Credentials are stored in this device's Keychain. The interface comes in dark and light with glass controls,
blue outgoing bubbles, and gray incoming bubbles.
Debug builds use the injected MockRepository by default; Release builds use the real gateway.
The inherited screens, Nostr transport, and crypto dependencies have been removed.

## Saved history and delivery

Live builds with a prepared phone profile read saved conversation history through
Nessa's native retained-sync engine. The native owner controls progress, access
withdrawal and retained readability. Fresh connected native evidence is required
before sending. A private, bounded legacy cache remains available only when no
phone profile exists; it is never substituted for native history on a damaged,
unavailable or retired profile.

Live chat creation and sends save frozen request identities before dispatch. An
uncertain delivery reappears after restart with Check and Retry actions; reconnect
does not replay it. Confirmation clears only the original unchanged draft. New
intents wait for pending delivery to resolve. Known first-attempt model/photo
refusals retain the draft and release the pending slot; later uncertain refusals
remain pending until stronger confirmation is available.

## Connection settings

Settings show connection status and the connected or saved gateway endpoint,
with a separate **Disconnect** or **Connect** button. Technical pairing controls, **Conversations on this
phone**, and the per-chat **Sync this conversation** action are removed from the
normal UI. Disconnect is a local pause, not remote device revocation.

The intended phone authorization is one read/write approval for the owner's
current and future chats. The current gateway's paired-device contract still
requires per-chat grants; removing those controls does not widen its authority.
The gateway capability is tracked in [issue #811](https://github.com/nessalabs/nessa-agent/issues/811).
Existing native profiles retain their original access rules until that capability
is implemented and explicitly authorized.

## Remaining product work

Audio attachments, push notifications,
full transcript pagination and uncertain deletion recovery remain
unfinished. Physical-device execution and broader backlog/failure experiments
are still required. Supply a real gateway credential and reachable product and
native addresses before testing a deployment.

Simulator builds need ad hoc signing for Keychain access; an unsigned build can
compile but fails credential storage with errSecMissingEntitlement (-34018).


## Archive and delete chats

Press and hold a chat in any list for **Archive** and **Delete**; in Agents a swipe to the left offers them too. Each asks in an alert first; Delete permanently deletes that conversation through the gateway. Archived chats are listed under **Settings → Archived chats**, where a swipe unarchives one. Remote notification delivery is not implemented.

## Alerts and the Lock Screen card

The phone makes its own alerts from what it hears while connected: with the app open, and for up to 25 seconds after it left the screen while a chat still works. `WorkAlertsModel` compares one moment with the next and tells what changed; a review's own options are the alert's buttons. Each kind can be turned off under **Settings → Alerts**.

While the phone isn't connected, its computer can have an alert sent through Nessa Cloud and Apple (`RemoteAlert`). The phone tells each computer it connects to where Apple finds it and which kinds are on (`phoneAlerts.set`), or to stop. Such an alert is one short line and ids, and stands for the phone's own alert about the same thing: it goes when that one would. Sending needs Apple's key in Nessa Cloud, which isn't set up yet. An app Xcode installed is reached with a development key, one from TestFlight or the App Store with a production key.

`WorkCardModel` keeps a Live Activity of the chats at work. `Sources/NessaWorkCard` holds what the card says and its view, and `App/NessaWork` is the widget that draws it. Once the phone stops listening the card is marked old and shows no running clock.

## Dependency injection and development

`App/Nessa/NessaApp.swift` is the app composition entry point. `Sources/NessaFeatures/Composition/NessaDependencies.swift` constructs either live adapters or in-memory development adapters. Pages receive a view model from that container; view models receive a `MessagingService`, credential and preferences ports, a snapshot session, and a recovery policy. They never construct infrastructure.

Debug defaults to fake data: twelve chats with scrollable message histories. Send, create, archive, and delete work in memory. Restarting resets development data. Set `NESSA_MODE=live` in the Xcode scheme environment to use your real backend during Debug. With it, `NESSA_TEST_CLOUD` can hold the contents of a `nessa-cloud.json`, to sign in to a Nessa Cloud running on this Mac (`pnpm local` in nessa-pages writes `local/.state/<pages port>/nessa-cloud.json`, by default `local/.state/8787/nessa-cloud.json`) instead of the released one. Release always selects live. Tests and previews can inject a custom repository with `NessaDependencies.development(repository:)`.

Source layout:

- `Domain/`: chat models, attachment values, and the three-pin policy.
- `Application/`: repository and persistence ports, use cases and input validation.
- `Infrastructure/`: WebSocket repository, attachment HTTP transport, mock repository, Keychain and preferences adapters.
- `Composition/`: dependency wiring and build-mode selection.
- `Presentation/ViewModels/`: observable screen state and async action coordination.
- `Presentation/Features/`: Today, projects, tasks, artifacts, new chat, search and settings, each a screen that draws and a coordinator that decides.
- `Presentation/Pages/`: Agents, thread, decision, account, devices and connection.
- `Presentation/Composites/`: feature sections such as headers, permission cards, composer and attachment tray.
- `Presentation/Components/`: leaf controls, bubbles, avatars and platform picker bridges.
- `NessaDesignSystem/`: shared visual tokens, shapes, glass and scroll-dependent header blur.

The plus menu provides Camera, Photos and Add Files. Camera requires a physical iPhone; the simulator reports that it is unavailable. The system photo picker needs no broad photo-library permission. Draft attachments stay until a send succeeds. Photos retain their 5 MiB each / 10 MiB combined limits; general files use a 64 MiB message budget. Native uploads use `attachments.beginUpload` and `attachments.writeUpload` pieces; the WebSocket verification path uses a single-use-ticket `PUT /attachments`. Tickets are never logged, and HTTP redirects and cookies are disabled. General files send original digest, media type, size and name in `uploads`. The gateway verifies and places their bytes where the selected agent runs before dispatching its prompt. Both phone journals retain those references for exact send/receipt recovery. File tiles show original metadata without inventing a local path. Opening a sent file in a chat, or an artifact of the computer's library, streams it back with `artifacts.read` in 32 KiB ranges straight to a `.part` file (hashed as it arrives, size and SHA-256 checked at the end) and shows it in Quick Look. Files are kept in a 200 MB cache in Caches/FilePreviews keyed by digest under their real names, evicting the least recently opened (never one open or downloading); a kept file reopens with no network, and a file larger than the cache is kept only while shown. Linked files (a path only) show their name and cannot be opened. A project's Artifacts page lists the computer's library (`artifacts.list`). A page an agent wrote runs with no network and no stored data, and a dashboard's numbers are worked out on the phone by the desktop's rules. See gateway [#1149](https://github.com/nessalabs/nessa-agent/issues/1149).

The waveform starts Apple speech recognition and fills the message field with text. Stop dictation, review the text, and tap Send. Live mode requests microphone and speech-recognition permission; development mode injects a mocked transcript. Physical-iPhone microphone verification remains outstanding. The menu has no Clear Draft action.

New phone chats retain the gateway's default model when it supports images, otherwise selecting an image-capable model from the gateway's advertised list. Existing chats retain their model. If no offered model supports images, photo sending reports the refusal and keeps the draft. The local Codex image-input fix is tracked in [gateway PR #779](https://github.com/nessalabs/nessa-agent/pull/779); other gateways need that support before Codex photo sending will work.

## Header behavior

On iOS 26, header and composer controls use `safeAreaBar` with the system’s soft scroll-edge effect. The system supplies the gradual blur as content passes underneath; no custom material rectangle overlays it. Earlier supported versions use a scroll-dependent material fallback. The chat header uses a 44-point avatar and compact 15-point label.

References: [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass), [safeAreaBar](https://developer.apple.com/documentation/swiftui/view/safeareabar(edge:alignment:spacing:content:)), [soft scroll-edge effect](https://developer.apple.com/documentation/swiftui/scrolledgeeffectstyle/soft). Apple documents the platform behavior; the compact dimensions are Nessa’s design choices, not published Messages internals.

## Agent platform direction

Nessa is the first live integration, not a restriction on agent identity. `AgentProfile` holds provider-independent IDs and display names. `AgentDirectory` handles discovery independently of `MessagingRepository`; the composition root can inject different adapters for each. Conversation-to-agent associations are keyed by conversation ID, so multiple conversations can retain the same agent identity.

The intended MCP bridge is a server-side integration: authenticated agents register a stable profile, then create or publish conversation messages through the gateway. The iPhone remains a client of that gateway; it does not host the MCP server or carry provider credentials. Registration will need authenticated ownership, revocation, capabilities, event delivery, and mappings between external agent IDs and conversation IDs. This describes the planned boundary; the basic standalone MCP service described later is not connected to the phone gateway yet. Current development and live Nessa adapters already share the same application ports and UI.


## Photos, reactions and replies

Photos now render as rounded image bubbles and rectangular draft thumbnails, with a looping swipeable stack for multiple photos, a View all gallery, and a full-screen zoomable viewer on iPhone. ImageIO downsamples off the UI thread before sending; a bounded identity-scoped device cache retains live uploads across relaunches. The current gateway exposes upload but no retrieval endpoint, so photos uploaded on another device or removed from the OS cache display an unavailable placeholder.

Long-press text, photo stacks, or file messages for styled Tapback reactions. The chat blurs and dims while the selected message stays highlighted. A wide, horizontally scrollable reaction strip sits above it; the additional-emoji thought-bubble control sits beside it, and Reply, Copy, and More actions sit below. Custom vector pink-heart artwork, native thumbs, and shared HA/!/? lettering match the supplied style. Applied badges sit outside the bubble and reserve clearance from the preceding message. Entry uses a short spring; Reduce Motion uses a fade. Photo stack thumbnails are prepared once off the main actor; the inline stack moves and tilts the front card to reveal the cards beneath, commits selection after the exit animation, and loops in either direction. The full-screen viewer uses native page transitions. Reply adds quoted context to the draft and sends it as text through the current gateway. Reactions persist locally for this gateway/device and use stable message identities; they are not sent to the current Nessa backend. Running agent turns show animated typing dots, respecting Reduce Motion. The custom header preserves UIKit’s interactive back gestures; full-content back swipes yield to inline photo stacks and the full-screen pager.

The independent basic agent MCP bridge (in a separate repository) implements five chat primitives with SQLite persistence. Its phone transport and push notification delivery remain future integration work; Nessa remains the only live app integration.

## Phone file stress

The `Phone file sending` macOS workflow builds this repository's production
Swift verifier and checks out public gateway source at an exact reviewed commit.
`scripts/verify-phone-files-stress.mjs` runs it inside that gateway's evaluation
suite (`verification/eval`), once with a Chromium window and once with WebKit.
Each run starts a real gateway with a scripted agent, opens the chat in the
window, follows it on a second connection, and keeps two other chats busy while
the Swift model sends PDF, ZIP and text files through both the prepared-command
journal and the durable outbox, three times over, including same-identity retries.
It then checks
the placed bytes, the original history references, one turn per identity, and that
the follower and the window saw every file. A missing browser, gateway or window
build fails the run; nothing is skipped.

To run it locally, build `swift build --product PhoneSyncVerification`, set
`NESSA_PHONE_FILES_VERIFIER` to the absolute `.build/debug/PhoneSyncVerification`
path, then run `node scripts/verify-phone-files-stress.mjs <gateway-root> <evidence-directory>`.
Name `chromium` or `webkit` after those to run one of them.
The gateway must have its dependencies and browsers installed, `nessa` and
`nessa-mcp` built, and its window built with `pnpm eval:web`.
This fixture drives the phone model and persistence; it does not operate a physical
phone's document picker.

The phone's strict wire grammar and its native package come from one gateway
revision, the `commit` in `Vendor/NessaNative/SOURCE.json`; the generator reads
its pin from there and the phone-file workflow checks out that revision. To
refresh both, set `commit` and `cargoLockSHA256` in SOURCE.json to the new
nessa-agent revision and push a pull request: the **Native package** workflow
builds the package on macOS and commits it to the branch (push again to check
it). Then run `scripts/generate-gateway-pairing.py` against a checkout of that
exact commit. Use `--check` to verify the output; do not edit generated limits
by hand. The same workflow fails a pull request whose vendored generated sources
are not what the recorded revision produces.
The ready-catalogue boundary tests retain both valid-at-limit admission and
over-limit refusal.

