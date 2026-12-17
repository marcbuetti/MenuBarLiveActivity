import AppKit
import Testing
@testable import MenuBarLiveActivity

@MainActor
struct NativePresentationTests {

    // The test runner has no `NSSupportsLiveActivities` key, so native Live
    // Activities are never available here.
    @Test func nativeIsUnavailableWithoutInfoPlistKey() {
        #expect(MenuBarLiveActivity.isNativeLiveActivityAvailable == false)
    }

    @Test func nativeWhenAvailableFallsBackToStatusItemPill() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(item) }
        let activity = MenuBarLiveActivity(statusItem: item, presentation: .nativeWhenAvailable)

        activity.setVisible(true)

        #expect(activity.isUsingNativeLiveActivity == false)
        #expect(item.button?.subviews.isEmpty == false)
    }

    @Test func compactSizeMakesThePillNarrower() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(item) }
        let activity = MenuBarLiveActivity(statusItem: item, name: "Downloading files")

        activity.setVisible(true)
        let regularWidth = item.length
        activity.setSize(.compact)
        let compactWidth = item.length

        #expect(compactWidth < regularWidth)
        #expect(item.button?.subviews.count == 1)
    }
}
