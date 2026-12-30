import NessaDesignSystem
import SwiftUI
import Testing

@testable import NessaFeatures

struct ShellChooserTests {
  @Test func narrowPhoneWindowChoosesPhoneShell() {
    let shell = AppShellKind.choose(
      size: CGSize(width: 393, height: 852),
      insets: EdgeInsets(top: 62, leading: 0, bottom: 34, trailing: 0)
    )
    #expect(shell == .phone)
    #expect(!shell.isWorkspace)
    #expect(!shell.supportsSidebarBeside)
    #expect(shell.metrics == .phone)
  }

  @Test func closedDuoWindowHasItsBarOnTheRight() {
    let shell = AppShellKind.choose(
      size: CGSize(width: 466, height: 678),
      insets: EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 84)
    )
    #expect(shell == .sideBar(.trailing))
    #expect(!shell.isWorkspace)
    #expect(!shell.supportsSidebarBeside)
    #expect(shell.metrics == .phone)
  }

  /// In split view the system keeps the side away from the other app.
  @Test func eitherHalfOfAnOpenedDuoHasItsBarOnTheOuterSide() {
    let half = CGSize(width: 475, height: 669)
    #expect(
      AppShellKind.choose(
        size: half, insets: EdgeInsets(top: 0, leading: 84, bottom: 34, trailing: 0))
        == .sideBar(.leading))
    #expect(
      AppShellKind.choose(
        size: half, insets: EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 84))
        == .sideBar(.trailing))
  }

  @Test func uprightOpenDuoChoosesUprightWorkspaceShell() {
    let shell = AppShellKind.choose(
      size: CGSize(width: 768, height: 1024),
      insets: EdgeInsets(top: 62, leading: 0, bottom: 34, trailing: 0)
    )
    #expect(shell == .workspace(upright: true))
    #expect(shell.isWorkspace)
    #expect(shell.isUprightWorkspace)
    #expect(!shell.supportsSidebarBeside)
    #expect(shell.metrics == .duo)
  }

  @Test func landscapeOpenDuoChoosesDockedWorkspaceShell() {
    let shell = AppShellKind.choose(
      size: CGSize(width: 1024, height: 768),
      insets: EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 84)
    )
    #expect(shell == .workspace(upright: false))
    #expect(shell.isWorkspace)
    #expect(!shell.isUprightWorkspace)
    #expect(shell.supportsSidebarBeside)
    #expect(shell.metrics == .duo)
  }

  @Test func shellBoundariesAt600ptAnd860pt() {
    let noTrailing = EdgeInsets(top: 44, leading: 0, bottom: 34, trailing: 0)
    let duoTrailing = EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 84)

    #expect(AppShellKind.choose(size: CGSize(width: 599, height: 800), insets: noTrailing) == .phone)
    #expect(
      AppShellKind.choose(size: CGSize(width: 599, height: 800), insets: duoTrailing)
        == .sideBar(.trailing)
    )
    #expect(AppShellKind.choose(size: CGSize(width: 800, height: 599), insets: noTrailing) == .phone)

    #expect(
      AppShellKind.choose(size: CGSize(width: 600, height: 600), insets: noTrailing)
        == .workspace(upright: true)
    )
    #expect(
      AppShellKind.choose(size: CGSize(width: 859, height: 600), insets: noTrailing)
        == .workspace(upright: true)
    )
    #expect(
      AppShellKind.choose(size: CGSize(width: 860, height: 600), insets: duoTrailing)
        == .workspace(upright: false)
    )
  }
}
