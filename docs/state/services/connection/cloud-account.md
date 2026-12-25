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
sourceRevision: "48d04c177714a16412c869a3b93d27770c667abf"
diagramLinks: {}
model:
  {
    "spec": "tla/CloudAccountScreens.tla",
    "config": "tla/CloudAccountScreens.cfg"
  }
modelCheck:
  sourceRevision: "48d04c177714a16412c869a3b93d27770c667abf"
  checker: tlc-1.7.4
  date: 2026-12-23T14:12:23.855Z
  config: tla/CloudAccountScreens.cfg
  modelDigest: 16e438d54534860de201a2419cd075059615ba58f5846070dc4c37ca8a774ea8
  states: 591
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
  EndedElsewhere --> SignedOut: Stay signed out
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
- When a later reading fails, an earlier one still counts. The screens say why
  the list is missing or old, and offer to read it again.
- The name and email are shown only for the account they were read for.

The model checks the first two and that the screens end at what the phone keeps,
with a control that breaks each. The Swift tests hold one answer back for the
first two.

## Known bounds

Nessa Cloud keeps only the hour in which a device was last used. So the screens
say when it was last seen, and never that it is awake. A refreshed list still
wakes a sleeping connection to a paired Mac, when the Mac was used in a later
hour than the one in which it fell asleep. A Mac whose last hour of use ended
more than five minutes ago is first tried after 30 seconds instead of at once.

A computer appears for pairing only after it signed where it is reached. Until
then it is "Not ready yet".

Removing a computer leaves its saved copies in Nessa Cloud. The phone does not
offer to delete them, because the native core has no call for that yet.

The phone learns that it was removed elsewhere when it next asks Nessa Cloud:
when Settings, the account or the devices are opened, or while pairing. A paired
Mac keeps working until then and after.
