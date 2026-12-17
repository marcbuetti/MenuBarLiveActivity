# MenuBarLiveActivity

**MenuBarLiveActivity** is an open-source Swift package that turns your app's own menu bar icon into an **Extended Live Activity** — a Live Activity–style pill with progress, a spinner, symbols, colours and your status item's menu still attached.
It works on macOS 14 and newer without any external dependencies, and on macOS 27.3 and newer the same API can optionally drive a **Native Live Activity** instead.

**Extended or Native?** The Extended Live Activity does more than the system's own: it lives in your status item and keeps its menu, animates a real spinner, supports any tint colour and two sizes, and needs no extension or sandbox. The Native Live Activity is the system's look, placed by macOS. Use one, the other, or let the package pick native when available — see [Native Live Activities](#native-live-activities-macos-273).

<img width="469" height="38" alt="MenuBarLiveActivity" src="https://github.com/user-attachments/assets/d416c489-e783-4ca0-969f-f62b3080fd58" />

## Features

- 🎛️ Show or hide the Live Activity at any time
- 📊 Determinate progress (downloads, timers, tasks …)
- 🔄 Indeterminate spinner mode
- ✅ SF Symbols in place of the ring (e.g. checkmark or warning) with animated transitions
- 🎨 Animated tint color, label and width changes
- 📏 Two sizes: regular, or compact to match native Live Activities
- ♿️ VoiceOver support – name and progress are exposed while the pill is visible
- 🖥️ Attaches to your own `NSStatusItem` – the icon turns into the Extended Live Activity and clicking it still opens your menu
- 🍏 Optional Native Live Activity on macOS 27.3+, with automatic fallback to the Extended Live Activity
- 📦 Zero external dependencies – pure AppKit (ActivityKit is only used, weak-linked, for the native option)

## Requirements

- macOS 14 or newer (native Live Activities: macOS 27.3 or newer)
- Swift 6 / Xcode 26 or newer (tested with Xcode 27.3 and the macOS 27.3 SDK)

## Installation

### Swift Package Manager (Xcode)

1. In Xcode go to **File → Add Package Dependencies…**
2. Paste the repository URL:
   ```
   https://github.com/marcbuetti/MenuBarLiveActivity.git
   ```
3. Choose **Up to Next Major Version** starting at `2.3.0` and add the `MenuBarLiveActivity` library to your app target.

### Swift Package Manager (`Package.swift`)

```swift
dependencies: [
    .package(url: "https://github.com/marcbuetti/MenuBarLiveActivity.git", from: "2.3.0")
],
targets: [
    .target(
        name: "YourApp",
        dependencies: ["MenuBarLiveActivity"]
    )
]
```

## Usage

```swift
import AppKit
import SwiftUI
import MenuBarLiveActivity

@main
struct MyApp: App {

    private let activity: MenuBarLiveActivity

    init() {
        let icon = NSImage(systemSymbolName: "livephoto", accessibilityDescription: nil)!
        self.activity = MenuBarLiveActivity(icon: icon)
    }

    var body: some Scene {
        WindowGroup {
            ContentView(activity: activity)
        }
    }
}
```

Drive the activity through its public API:

```swift
activity.setVisible(true)              // show / hide
activity.setName("Downloading…")       // update label (animates width)
activity.setProgress(0.42)             // 0.0 … 1.0
activity.setIndeterminate(true)        // spinner mode
activity.setTintColor(.systemGreen)    // animated color change
activity.setSize(.compact)             // native Live Activity size
activity.setSymbol(systemName: "checkmark.circle.fill")   // symbol instead of the ring
activity.setSymbol(nil)                // back to the progress ring
activity.setPresentation(.nativeWhenAvailable)   // native Live Activity on macOS 27.3+
```

### Symbols instead of the ring

The indicator slot can show an SF Symbol instead of the progress ring — useful to signal a state once the work is done or failed. Switching between the ring and a symbol crossfades and scales the indicator; switching from one symbol to another uses the system's symbol replace animation. Progress and indeterminate state are kept while a symbol is shown, so going back to the ring picks up where it left off.

```swift
// Update finished
activity.setSymbol(systemName: "checkmark.circle.fill", accessibilityDescription: "Finished")

// Update failed: warning sign in the symbol's own colours on a red pill
activity.setTintColor(.systemRed)
activity.setSymbol(systemName: "exclamationmark.triangle.fill",
                   accessibilityDescription: "Failed",
                   rendering: .multicolor)

// Any symbol image works, not just SF Symbols by name
activity.setSymbol(myImage, rendering: .monochrome(.systemYellow))
```

The `rendering` parameter mirrors the SF Symbols rendering modes:

| Mode | Effect |
| --- | --- |
| `.monochrome(color)` | Single colour, defaults to the style's text colour. Multi-layer symbols keep their cut-out glyph. |
| `.hierarchical(color)` | One base colour; the system derives lighter shades for secondary layers. |
| `.multicolor` | The symbol's built-in colours, e.g. yellow for `exclamationmark.triangle.fill`. Symbols without a multicolor variant fall back to monochrome. |

Symbols are rendered at `Style.symbolPointSize` / `Style.symbolWeight`; by default the glyph matches the ring's diameter for the current size. The accessibility description of the image is exposed to VoiceOver while the symbol is visible.

### Native Live Activities (macOS 27.3+)

Since macOS 27.3 apps can show real Live Activities in the menu bar through ActivityKit. Opt in with the `.nativeWhenAvailable` presentation and the same API drives a Native Live Activity instead of the Extended Live Activity (`.extended`, the default):

```swift
let activity = MenuBarLiveActivity(icon: icon, menu: menu, presentation: .nativeWhenAvailable)
// or switch at any time, also while visible:
activity.setPresentation(.nativeWhenAvailable)
activity.setPresentation(.extended)
```

Like the Extended Live Activity, the native one replaces your status item: the item is hidden while the native activity is shown and returns when it ends. Whenever the native activity can't be used, the Extended Live Activity is shown instead — on macOS older than 27.3, when Live Activities are turned off, or when the setup below is missing. `MenuBarLiveActivity.isNativeLiveActivityAvailable` and `activity.isUsingNativeLiveActivity` tell you which one is active.

Setup for the native option:

1. Add `NSSupportsLiveActivities` = `YES` to your app's Info.plist.
2. Add a **Widget Extension** target to your app (App Sandbox enabled, as for every widget extension) and link the `MenuBarLiveActivityWidget` library to it.
3. Use the provided widget in the extension's bundle:

   ```swift
   import WidgetKit
   import MenuBarLiveActivityWidget

   @main
   struct MyWidgets: WidgetBundle {
       var body: some Widget {
           if #available(macOS 27.3, *) {
               MenuBarLiveActivityWidget()
           }
       }
   }
   ```

How the two compare:

| | Extended Live Activity | Native Live Activity |
| --- | --- | --- |
| macOS version | 14+ | 27.3+ |
| Position | Replaces your status item's icon in place | Separate pill placed by the system; your status item is hidden meanwhile |
| Click | Opens your `NSMenu` or window | Handled by the system |
| Indeterminate | Spinning arc | Ring that refills every 1.5 s |
| Look | Tint colour, two sizes, custom style | System look (dark capsule); ring, symbol and text from the activity |
| Requirements | None | Info.plist key, widget extension, App Sandbox |

Notes:

- Only SF Symbols set with `setSymbol(systemName:…)` are shown by the native activity; other images fall back to the ring there.
- The system only accepts a new native activity while the app is in the foreground. Showing the activity from the background (or from an app without a Dock icon that isn't active) falls back to the Extended Live Activity; updates to an already running native activity work from the background.
- Live Activities can't run their own animations, so in indeterminate mode the native ring fills in a loop that the package restarts every 1.5 s instead of spinning.
- Native activities outlive your process. A leftover from a previous run (for example after a crash) is ended when the activity is shown again; call `setVisible(false)` before quitting to end it right away.
- If the user dismisses the native activity, it counts as hidden; call `setVisible(true)` to show it again.

### Menu or custom window

Pass an `NSMenu` and clicking the pill opens it — this is the recommended setup. If you prefer to present your own window or popover instead of a menu, keep the status item's `menu` set to `nil` and, on macOS 27 and newer, adopt `NSStatusItem.expandedInterfaceDelegate` so the system can handle keyboard navigation and menu-bar tracking for your window. The activity only touches the status item's button and never interferes with that delegate.

### Size

The pill comes in two sizes. `.regular` is the original, more prominent pill (20 pt ring, 13 pt semibold title). `.compact` uses the metrics of a native macOS Live Activity in the menu bar (16 pt ring, 10 pt regular title, tighter spacing), so it sits in the menu bar just like the system's own activities. Pick one in the style or switch at any time — for example from a user setting:

```swift
let activity = MenuBarLiveActivity(icon: icon, style: .init(size: .compact))
activity.setSize(.regular)   // a visible pill is rebuilt at the new size
```

A custom `font` or `symbolPointSize` passed to the style always wins over the size's defaults.

### Custom style

```swift
let style = MenuBarLiveActivity.Style(
    tintColor: .systemIndigo,
    textColor: .white,
    font: .systemFont(ofSize: 13, weight: .semibold)
)

let activity = MenuBarLiveActivity(icon: icon, style: style)
```

## Demo

A complete SwiftUI demo app is included in the `Demo/` folder of this repository.
Open `Demo/MenuBarLiveActivityDemo.xcodeproj` in Xcode and run the `MenuBarLiveActivityDemo` scheme.

## License

Released under the MIT License.
