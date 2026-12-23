---
id: "connection-cloud-account"
title: "Sign in to Nessa on the phone"
kind: "statechart"
status: "implemented"
summary: "The screens show who the phone keeps as signed in, and the devices
  listed for that account."
parent: "connection"
sources:
  [
    "Sources/NessaFeatures/Domain/Pairing/NessaCloudAccount.swift",
    "Sources/NessaFeatures/Application/NessaCloud.swift",
    "Sources/NessaFeatures/Infrastructure/Native/NativeNessaCloudAccount.swift",
    "Sources/NessaFeatures/Presentation/ViewModels/NessaCloudViewModel.swift",
    "Sources/NessaFeatures/Presentation/Pages/AccountView.swift",
    "Sources/NessaFeatures/Presentation/Composites/CloudPairingSection.swift",
    "Tests/NessaFeaturesTests/NessaCloudPairingTests.swift"
  ]
sourceRevision: "20ac45e83fdedd524beaae7651e29413bd7bbb0e"
diagramLinks: {}
model:
  {
    "spec": "tla/CloudAccountScreens.tla",
    "config": "tla/CloudAccountScreens.cfg"
  }
modelCheck:
  sourceRevision: "20ac45e83fdedd524beaae7651e29413bd7bbb0e"
  checker: tlc-1.7.4
  date: 2026-12-23T14:01:49.877Z
  config: tla/CloudAccountScreens.cfg
  modelDigest: d719fed15c35c4ad6e8f1ef901ae4aa119924970dacf932d948e1d0a00b7ab6e
  states: 634
  held:
    - ShownIsKept
    - ListIsOfShown
    - RemovedStaysGone
  broke: []
  unchecked: []
---
# Sign in to Nessa, and the list of devices

A person signs in once. The phone then shows whose account it is and the devices
signed in to it, can remove another of them, and can connect to a computer on the
list that this phone can reach. The computer's owner still approves the phone.

```mermaid
stateDiagram-v2
  [*] --> SignedOut
  SignedOut --> SignedIn: Sign in
  SignedIn --> SignedOut: Sign out
  SignedIn --> EndedElsewhere: Removed on another device, or unused for 90 days
  EndedElsewhere --> SignedIn: Sign in
```

## Who owns what

| Fact | Owner |
|---|---|
| Whether the phone is signed in, and why not | The native core, in one Keychain item. Its rules, PHONECLOUD-001 to 009, are in nessa-agent, `design/features/gateway/phone-cloud-account.md` |
| Which devices are signed in, and the person's name and email | Nessa Cloud. The phone keeps neither |
| What the screens show | `NessaCloudViewModel` |
| Whether this phone may control a computer | That computer's owner |

The view model never concludes who is signed in from how a step ended. It reads
it from the phone after each step, and the reading that began last decides. So a
sign-in, a sign-out and a refusal can end in any order.

## Late answers

Reading the devices takes a moment, and other things can happen meanwhile:

- A list read before a device was removed does not bring it back.
- A list says which account it is of, and is shown only under that account.
- The name and email are shown only for the account they were read for.

The model checks the first two and that the screens end at what the phone keeps,
with a control that breaks each. The Swift tests hold one answer back for the
first two.

## Known bounds

Nessa Cloud keeps only the hour in which a device was last used. So the screens
say when it was last seen, and never that it is awake. For the same reason, a
refreshed list wakes a sleeping connection to a paired Mac only in the first
minutes of an hour. The connection's own retries, and Reconnect, do not depend
on it.

The phone learns that it was removed elsewhere when it next asks Nessa Cloud:
when Settings, the account or the devices are opened, or while pairing. A paired
Mac keeps working until then and after.
