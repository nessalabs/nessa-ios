import Foundation

#if os(iOS)
  import UIKit
#endif

/// The name this phone is listed by in the person's Nessa account and shown
/// by on their Mac. Without the device-name entitlement iOS answers the
/// model ("iPhone"), which the native core also falls back on.
enum PhoneDeviceName {
  @MainActor static func current() -> String {
    #if os(iOS)
      UIDevice.current.name
    #else
      Host.current().localizedName ?? "iPhone"
    #endif
  }
}
