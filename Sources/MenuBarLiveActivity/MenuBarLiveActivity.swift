//
//  MenuBarLiveActivity.swift
//  MenuBarLiveActivity
//

import AppKit
import Symbols
import MenuBarLiveActivityShared
import os

/// A pill-shaped "live activity" view rendered inside an `NSStatusItem`.
///
/// Configure the activity with an icon and an optional menu, then drive its
/// state through ``setVisible(_:)``, ``setProgress(_:)``, ``setName(_:)``,
/// ``setIndeterminate(_:)``, ``setTintColor(_:)`` and
/// ``setSymbol(_:rendering:)``. While visible the pill replaces the status
/// item's icon and is sized to fit the current name; updates to the name
/// animate the pill's width in place. Showing and hiding use the same
/// Apple-style scale + opacity transition at full width — the pill never
/// grows into place. The progress ring can be swapped for an SF Symbol
/// (for example a checkmark or a warning sign) with an animated transition.
///
/// This pill is the *Extended Live Activity*. On macOS 27.3 and newer the
/// activity can instead be presented as a native Live Activity, see
/// ``Presentation`` and ``setPresentation(_:)``. The same API drives both,
/// and the Extended Live Activity is used whenever the native one is not
/// available.
///
/// All public API is main-actor isolated and must be called on the main thread.
@MainActor
public final class MenuBarLiveActivity {

    /// Visual and timing configuration for a ``MenuBarLiveActivity``.
    ///
    /// Pass a customised `Style` to the initializer to change colours, font
    /// or animation durations. All values have sensible defaults that
    /// match the system menu bar look.
    public struct Style {
        /// Background colour of the pill.
        public let tintColor: NSColor
        /// Colour used for the title text and the progress ring.
        public let textColor: NSColor
        /// Pill size, see ``MenuBarLiveActivity/Size``. Can be changed later
        /// with ``MenuBarLiveActivity/setSize(_:)``.
        public let size: Size
        /// Font of the title label. When no font is passed to the
        /// initializer this is the default font of ``size``, and it follows
        /// later size changes.
        public let font: NSFont
        /// Duration of the animation when the determinate progress value changes.
        public let progressAnimationDuration: TimeInterval
        /// Duration of the animation when the pill's width changes because the
        /// name was updated.
        public let widthAnimationDuration: TimeInterval
        /// Duration of the colour-crossfade triggered by ``setTintColor(_:)``.
        public let tintAnimationDuration: TimeInterval
        /// Duration of the scale + opacity transition used when the pill is
        /// shown or hidden.
        public let showHideAnimationDuration: TimeInterval
        /// Time it takes the indeterminate spinner to complete one full revolution.
        public let indeterminateRotationDuration: TimeInterval
        /// Fraction of the progress arc that is drawn while in indeterminate
        /// mode (`0.0`–`1.0`). The visible segment rotates around the ring.
        public let indeterminateArcLength: CGFloat
        /// Duration of the transition when the progress ring is swapped for
        /// a symbol (or back) via ``MenuBarLiveActivity/setSymbol(_:rendering:)``.
        public let symbolAnimationDuration: TimeInterval
        /// Point size used to render symbols shown in place of the ring.
        /// When not passed to the initializer this follows ``size`` so the
        /// glyph matches the ring's diameter.
        public let symbolPointSize: CGFloat
        /// Font weight used to render symbols shown in place of the ring.
        public let symbolWeight: NSFont.Weight
        // Whether font / symbol size were chosen by the caller rather than
        // derived from the size.
        let hasCustomFont: Bool
        let hasCustomSymbolPointSize: Bool

        /// Creates a style. Every parameter has a default; override only what
        /// you want to change.
        public init(
            tintColor: NSColor = .systemBlue,
            textColor: NSColor = .white,
            size: Size = .regular,
            font: NSFont? = nil,
            progressAnimationDuration: TimeInterval = 0.3,
            widthAnimationDuration: TimeInterval = 0.25,
            tintAnimationDuration: TimeInterval = 0.3,
            showHideAnimationDuration: TimeInterval = 0.3,
            indeterminateRotationDuration: TimeInterval = 1.0,
            indeterminateArcLength: CGFloat = 0.25,
            symbolAnimationDuration: TimeInterval = 0.45,
            symbolPointSize: CGFloat? = nil,
            symbolWeight: NSFont.Weight = .semibold
        ) {
            self.tintColor = tintColor
            self.textColor = textColor
            self.size = size
            self.font = font ?? size.metrics.font
            self.hasCustomFont = font != nil
            self.hasCustomSymbolPointSize = symbolPointSize != nil
            self.progressAnimationDuration = progressAnimationDuration
            self.widthAnimationDuration = widthAnimationDuration
            self.tintAnimationDuration = tintAnimationDuration
            self.showHideAnimationDuration = showHideAnimationDuration
            self.indeterminateRotationDuration = indeterminateRotationDuration
            self.indeterminateArcLength = indeterminateArcLength
            self.symbolAnimationDuration = symbolAnimationDuration
            self.symbolPointSize = symbolPointSize ?? size.metrics.symbolPointSize
            self.symbolWeight = symbolWeight
        }
    }

    /// How a symbol shown via ``setSymbol(_:rendering:)`` is coloured.
    ///
    /// Mirrors the SF Symbols rendering modes. Not every symbol supports
    /// every mode; the system falls back to monochrome when a variant is
    /// missing.
    public enum SymbolRendering: Equatable, Sendable {
        /// Single colour for the whole glyph. `nil` uses ``Style/textColor``.
        case monochrome(NSColor? = nil)
        /// One base colour; the system derives lighter shades for the
        /// secondary and tertiary layers.
        case hierarchical(NSColor)
        /// The symbol's built-in colours (e.g. yellow for
        /// `exclamationmark.triangle.fill`). Symbols without a multicolor
        /// variant are drawn monochrome in ``Style/textColor`` instead.
        case multicolor
    }

    /// Size of the status item pill.
    public enum Size: Equatable, Sendable {
        /// The original, larger pill: 20 pt ring and 13 pt semibold title.
        case regular
        /// Matches the metrics of a native macOS Live Activity in the menu
        /// bar: 16 pt ring, 10 pt title and tighter spacing.
        case compact

        struct Metrics {
            let height: CGFloat
            let leftPadding: CGFloat
            let rightPadding: CGFloat
            let spacing: CGFloat
            let indicatorDiameter: CGFloat
            let indicatorLineWidth: CGFloat
            let font: NSFont
            let symbolPointSize: CGFloat
        }

        var metrics: Metrics {
            switch self {
            case .regular:
                Metrics(height: 24, leftPadding: 6, rightPadding: 12, spacing: 8,
                        indicatorDiameter: 20, indicatorLineWidth: 3.5,
                        font: .systemFont(ofSize: 13, weight: .semibold), symbolPointSize: 16)
            case .compact:
                // Measured from native Live Activities on macOS 27.3. The
                // label's own ~2 pt inset is part of the spacing / padding.
                Metrics(height: 24, leftPadding: 6, rightPadding: 4, spacing: 1,
                        indicatorDiameter: 16, indicatorLineWidth: 3,
                        font: .systemFont(ofSize: 10, weight: .regular), symbolPointSize: 13)
            }
        }
    }

    /// Where the activity is shown while it is visible.
    public enum Presentation: Equatable, Sendable {
        /// The Extended Live Activity: the pill in the app's own status
        /// item, replacing its icon, with the status item's menu, tint
        /// colours, sizes and an animated spinner. This is the default and
        /// works on every supported macOS version.
        case extended
        /// A native Live Activity (macOS 27.3+) when the system allows it,
        /// otherwise the Extended Live Activity. Like the pill, the native activity
        /// replaces the status item: the item is hidden while the native
        /// activity is shown and comes back when it ends.
        ///
        /// Requires `NSSupportsLiveActivities` in the app's Info.plist and a
        /// widget extension that includes `MenuBarLiveActivityWidget` from
        /// the `MenuBarLiveActivityWidget` library.
        case nativeWhenAvailable
    }

    /// Whether native Live Activities can be used right now: macOS 27.3+,
    /// `NSSupportsLiveActivities` in the app's Info.plist and Live Activities
    /// enabled by the user. A missing widget extension is only detected when
    /// the activity is started; the Extended Live Activity is used then.
    public static var isNativeLiveActivityAvailable: Bool {
        guard #available(macOS 27.3, *) else { return false }
        return NativeLiveActivityController.isAvailable
    }

    /// `true` while the activity is shown as a native Live Activity rather
    /// than as the Extended Live Activity.
    public var isUsingNativeLiveActivity: Bool {
        guard #available(macOS 27.3, *) else { return false }
        return nativeController?.isRunning ?? false
    }

    private let statusItem: NSStatusItem
    private let style: Style
    private var presentation: Presentation
    // Typed as `AnyObject` because stored properties can't be limited to
    // macOS 27.3; see `nativeController`.
    private var nativeControllerStorage: AnyObject?
    // Whether the status item is currently hidden because the native
    // activity replaces it.
    private var statusItemHiddenForNative = false
    // AppKit persists `NSStatusItem.isVisible`. This flag survives a crash
    // while the item is hidden so the next launch can show it again.
    private static let statusItemHiddenDefaultsKey = "MenuBarLiveActivity.statusItemHiddenForNative"
    private static let logger = Logger(subsystem: "MenuBarLiveActivity", category: "native")

    private var pillContainer: NSView?
    private var progressLayer: CAShapeLayer?
    private var trackLayer: CAShapeLayer?
    // Parent of the track + progress layers so the whole ring can be
    // faded and scaled as one unit when swapping to a symbol.
    private var ringLayer: CALayer?
    // Image view that shows an SF Symbol in place of the ring.
    private var symbolView: NSImageView?
    private var titleLabel: NSTextField?
    private var widthConstraint: NSLayoutConstraint?
    private var hideTask: Task<Void, Never>?
    private var revealTask: Task<Void, Never>?
    // Puts the icon back only after the system finished closing the gap.
    private var iconRestoreTask: Task<Void, Never>?
    private var iconRestorePending = false
    // Invalidates stale hide-animation completions after a re-show.
    private var hideGeneration: UInt64 = 0

    private let widthLinkProxy = DisplayLinkProxy()
    private var widthDisplayLink: CADisplayLink?
    private var widthAnimStartTime: CFTimeInterval = 0
    private var widthAnimStartWidth: CGFloat = 0
    private var widthAnimEndWidth: CGFloat = 0
    private var widthAnimDuration: TimeInterval = 0

    private var isVisible: Bool = false
    private var progressValue: CGFloat = 0
    private var name: String
    private var isIndeterminate: Bool = false
    private var currentTintColor: NSColor
    // Symbol currently shown instead of the ring, if any, and how it is
    // coloured.
    private var symbolImage: NSImage?
    // SF Symbol name when the symbol was set by name; used to detect
    // colour-only changes.
    private var symbolName: String?
    private var symbolRendering: SymbolRendering = .monochrome()

    // Current pill size; starts as `style.size`, changed by `setSize(_:)`.
    private var size: Size
    // Set while the pill is rebuilt for a new size, so the button's
    // original icon / settings saved earlier are kept.
    private var isRebuildingPill = false

    private var metrics: Size.Metrics { size.metrics }
    private var pillHeight: CGFloat { metrics.height }
    private var leftPadding: CGFloat { metrics.leftPadding }
    private var rightPadding: CGFloat { metrics.rightPadding }
    private var spacing: CGFloat { metrics.spacing }
    private var indicatorDiameter: CGFloat { metrics.indicatorDiameter }
    private var indicatorLineWidth: CGFloat { metrics.indicatorLineWidth }
    private var titleFont: NSFont { style.hasCustomFont ? style.font : metrics.font }
    private var symbolPointSize: CGFloat {
        style.hasCustomSymbolPointSize ? style.symbolPointSize : metrics.symbolPointSize
    }

    private var savedImage: NSImage?
    private var savedTitle: String = ""
    // Original `statusItem.length` value (typically a sentinel like
    // `variableLength`) so we can hand the click-target's width back to the
    // system as soon as the pill is gone.
    private var savedLength: CGFloat = NSStatusItem.variableLength
    // The button's default bezel paints a rectangular highlight in the
    // wider click target while the pill is still partially transparent.
    // We disable it during pill display and restore the original value on
    // hide so we don't change behaviour for callers that customise it.
    private var savedIsBordered: Bool = true
    // `isTransparent` stops the button from drawing anything at all (cell
    // background, focus ring, hover state) while still forwarding mouse
    // events to the menu. We toggle it on for the pill display and back to
    // the original value on hide.
    private var savedIsTransparent: Bool = false
    // Original accessibility label / tooltip, restored on hide.
    private var savedAccessibilityLabel: String?
    private var savedToolTip: String?

    /// Creates a live activity that drives an existing `NSStatusItem`.
    ///
    /// Use this initializer when you already own the status item, for example
    /// because you need to keep a reference to it for other purposes. The
    /// `icon` and `menu` arguments are convenience hooks that simply forward
    /// to `statusItem.button?.image` and `statusItem.menu` respectively — if
    /// you've already configured those on the status item you can leave them `nil`.
    ///
    /// - Parameters:
    ///   - statusItem: The status item the pill should attach to.
    ///   - icon: Optional icon applied to the status item's button.
    ///   - menu: Optional menu attached to the status item. The menu remains
    ///     available while the pill is visible — clicking the pill opens it.
    ///   - name: Initial title shown next to the progress ring.
    ///   - style: Visual / timing configuration. Defaults to system blue at the
    ///     system menu-bar font size.
    ///   - presentation: Where the activity is shown, see ``Presentation``.
    public init(
        statusItem: NSStatusItem,
        icon: NSImage? = nil,
        menu: NSMenu? = nil,
        name: String = "Updating Software",
        style: Style = Style(),
        presentation: Presentation = .extended
    ) {
        self.statusItem = statusItem
        self.name = name
        self.style = style
        self.size = style.size
        self.presentation = presentation
        self.currentTintColor = style.tintColor
        self.widthLinkProxy.callback = { [weak self] in
            self?.tickWidthAnimation()
        }
        if let icon {
            statusItem.button?.image = icon
        }
        if let menu {
            statusItem.menu = menu
        }
        // Undo a hide left behind by a previous run that ended while the
        // native activity was showing.
        if UserDefaults.standard.bool(forKey: Self.statusItemHiddenDefaultsKey) {
            statusItem.isVisible = true
            UserDefaults.standard.removeObject(forKey: Self.statusItemHiddenDefaultsKey)
        }
    }

    /// Creates a live activity and the `NSStatusItem` it lives in.
    ///
    /// The most common entry point: pass the icon and (optionally) the menu
    /// you'd normally configure on a status item and the activity will create
    /// the status item for you. While the pill is visible the icon is swapped
    /// out and replaced with the pill; the menu stays attached, so clicking
    /// the pill still opens it.
    ///
    /// - Parameters:
    ///   - icon: Icon shown in the menu bar while the activity is hidden.
    ///   - menu: Optional menu attached to the status item.
    ///   - name: Initial title shown next to the progress ring.
    ///   - style: Visual / timing configuration.
    ///   - presentation: Where the activity is shown, see ``Presentation``.
    public convenience init(
        icon: NSImage,
        menu: NSMenu? = nil,
        name: String = "Updating Software",
        style: Style = Style(),
        presentation: Presentation = .extended
    ) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.init(statusItem: item, icon: icon, menu: menu, name: name, style: style, presentation: presentation)
    }

    /// Shows or hides the pill.
    ///
    /// Showing and hiding both animate with the same scale + opacity
    /// transition (``Style/showHideAnimationDuration``) at full width.
    /// Calling this with the current value is a no-op. Calling it while a
    /// previous transition is still running cancels and reverses smoothly,
    /// so it's safe to bind directly to a SwiftUI `Toggle`.
    public func setVisible(_ visible: Bool) {
        guard isVisible != visible else { return }
        isVisible = visible
        if visible {
            if startNativeIfPossible() { return }
            showPillView()
        } else {
            if endNativeIfRunning() { return }
            hidePillView()
        }
    }

    /// Changes where the activity is shown, see ``Presentation``.
    ///
    /// When the activity is visible it moves over immediately: the pill
    /// animates out of the status item as the native activity appears, or
    /// the other way round. If the native activity can't be started the
    /// pill stays.
    public func setPresentation(_ presentation: Presentation) {
        guard self.presentation != presentation else { return }
        self.presentation = presentation
        guard isVisible else { return }
        switch presentation {
        case .nativeWhenAvailable:
            // The status item is hidden at once, so drop the pill without
            // animating it out.
            if startNativeIfPossible() { restoreIcon() }
        case .extended:
            if endNativeIfRunning() { showPillView() }
        }
    }

    /// Sets the determinate progress value in `0.0…1.0`.
    ///
    /// Values outside the range are clamped. The progress ring animates from
    /// its current value over ``Style/progressAnimationDuration``. Calls made
    /// while ``setIndeterminate(_:)`` is `true` are stored but not drawn until
    /// indeterminate mode is turned off.
    public func setProgress(_ value: Double) {
        let clamped = CGFloat(max(0.0, min(1.0, value)))
        progressValue = clamped
        if updateNativeIfRunning() { return }
        guard isVisible, !isIndeterminate else { return }
        if progressLayer == nil { showPillView() }
        animateStrokeEnd(to: clamped)
        updateAccessibility()
    }

    /// Updates the title shown next to the progress ring.
    ///
    /// If the pill is visible the label is updated in place and the pill width
    /// animates smoothly to fit the new text — there is no rebuild and no jump.
    public func setName(_ name: String) {
        self.name = name
        if updateNativeIfRunning() { return }
        guard
            isVisible,
            let label = titleLabel,
            pillContainer != nil
        else { return }

        label.stringValue = name
        label.sizeToFit()
        label.frame = NSRect(
            x: leftPadding + indicatorDiameter + spacing,
            y: (pillHeight - label.frame.height) / 2,
            width: label.frame.width,
            height: label.frame.height
        )

        let newPillWidth = leftPadding + indicatorDiameter + spacing + label.frame.width + rightPadding
        animatePillWidth(to: newPillWidth)
        updateAccessibility()
    }

    /// Changes the pill's tint colour and animates the crossfade.
    ///
    /// The new colour is remembered, so subsequent show / hide cycles use it
    /// as well. Pass any `NSColor`; `Color` values from SwiftUI can be bridged
    /// with `NSColor(_:)`.
    public func setTintColor(_ color: NSColor) {
        currentTintColor = color
        if updateNativeIfRunning() { return }
        guard
            isVisible,
            let layer = pillContainer?.layer
        else { return }

        let from = layer.presentation()?.backgroundColor ?? layer.backgroundColor
        let to = color.cgColor
        layer.removeAnimation(forKey: "backgroundColor")
        let animation = CABasicAnimation(keyPath: "backgroundColor")
        animation.fromValue = from
        animation.toValue = to
        animation.duration = style.tintAnimationDuration
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.backgroundColor = to
        layer.add(animation, forKey: "backgroundColor")
    }

    /// Switches the progress ring between a determinate value and an
    /// indeterminate spinning arc.
    ///
    /// In indeterminate mode the ring shows a partial arc
    /// (``Style/indeterminateArcLength``) that rotates around the centre.
    /// The most recent value passed to ``setProgress(_:)`` is retained and
    /// restored when indeterminate mode is turned off.
    public func setIndeterminate(_ indeterminate: Bool) {
        guard isIndeterminate != indeterminate else { return }
        isIndeterminate = indeterminate
        if updateNativeIfRunning() { return }
        guard isVisible, let layer = progressLayer else { return }
        if indeterminate {
            startSpin(on: layer)
        } else {
            stopSpin(on: layer)
        }
        updateAccessibility()
    }

    /// Shows a symbol image in place of the progress ring, or restores the
    /// ring when `image` is `nil`.
    ///
    /// Use this to signal a state rather than progress — a checkmark when
    /// an update finished or a warning sign when it failed. Switching from
    /// the ring to a symbol (and back) crossfades and scales the indicator;
    /// switching from one symbol to another uses the system's symbol
    /// replace transition. The symbol is rendered at
    /// ``Style/symbolPointSize`` and ``Style/symbolWeight``.
    ///
    /// The progress value and indeterminate state are kept while a symbol
    /// is shown, so restoring the ring picks up where it left off. Combine
    /// this with ``setTintColor(_:)`` to recolour the whole pill as well.
    ///
    /// - Parameters:
    ///   - image: A symbol image, typically created with
    ///     `NSImage(systemSymbolName:accessibilityDescription:)`. Pass `nil`
    ///     to show the progress ring again. The image's accessibility
    ///     description is exposed to VoiceOver while the symbol is visible.
    ///   - rendering: Colouring of the symbol, see ``SymbolRendering``.
    ///     Defaults to monochrome in ``Style/textColor``.
    public func setSymbol(_ image: NSImage?, rendering: SymbolRendering = .monochrome()) {
        applySymbol(image, name: nil, rendering: rendering)
    }

    /// Convenience for ``setSymbol(_:rendering:)`` that looks up an SF
    /// Symbol by name.
    ///
    /// - Parameters:
    ///   - systemName: Name of the SF Symbol, e.g. `"checkmark.circle.fill"`.
    ///   - accessibilityDescription: Optional description exposed to VoiceOver.
    ///   - rendering: Colouring of the symbol, see ``SymbolRendering``.
    public func setSymbol(
        systemName: String,
        accessibilityDescription: String? = nil,
        rendering: SymbolRendering = .monochrome()
    ) {
        let image = NSImage(systemSymbolName: systemName, accessibilityDescription: accessibilityDescription)
        applySymbol(image, name: systemName, rendering: rendering)
    }

    // Shared implementation of the two `setSymbol` entry points. `name`
    // identifies SF Symbols looked up by name so a call with the same
    // symbol but a different rendering is recognised as a colour-only
    // change (the system's replace transition misbehaves in that case).
    private func applySymbol(_ image: NSImage?, name: String?, rendering: SymbolRendering) {
        let previousImage = symbolImage
        let previousName = symbolName
        let hadSymbol = previousImage != nil
        symbolImage = image
        symbolName = name
        symbolRendering = rendering
        if updateNativeIfRunning() { return }
        guard isVisible, let symbolView, pillContainer != nil else { return }

        guard let image else {
            if hadSymbol { crossfadeIndicator(toSymbol: false) }
            updateAccessibility()
            return
        }

        let configured = configuredSymbolImage(image, rendering: rendering)
        symbolView.contentTintColor = tintColor(for: rendering)

        if !hadSymbol {
            // Ring → symbol.
            symbolView.image = configured
            crossfadeIndicator(toSymbol: true)
        } else if image === previousImage || (name != nil && name == previousName) {
            // Same glyph, new colouring: plain crossfade of the contents.
            let fade = CATransition()
            fade.type = .fade
            fade.duration = style.symbolAnimationDuration * 0.6
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            symbolView.layer?.add(fade, forKey: "symbol.recolor")
            symbolView.image = configured
        } else {
            // Symbol → symbol: let the system animate the glyph swap,
            // slowed slightly to match the ring ↔ symbol crossfade.
            symbolView.setSymbolImage(
                configured,
                contentTransition: .replace.downUp,
                options: .speed(0.7)
            )
        }
        updateAccessibility()
    }

    /// Changes the pill size, see ``Size``.
    ///
    /// A visible pill is rebuilt in place at the new size; the status item
    /// animates to the new width. Has no effect on a native Live Activity.
    public func setSize(_ size: Size) {
        guard self.size != size else { return }
        self.size = size
        guard isVisible, pillContainer != nil, let button = statusItem.button else { return }
        widthDisplayLink?.invalidate()
        widthDisplayLink = nil
        revealTask?.cancel()
        revealTask = nil
        hideTask?.cancel()
        hideTask = nil
        button.subviews.forEach { $0.removeFromSuperview() }
        pillContainer = nil
        progressLayer = nil
        trackLayer = nil
        ringLayer = nil
        symbolView = nil
        titleLabel = nil
        widthConstraint = nil
        isRebuildingPill = true
        showPillView()
        isRebuildingPill = false
    }

    /// Formerly switched the pill to a Liquid Glass background. Glass
    /// doesn't render properly inside the menu bar, so the option was
    /// removed; the pill always uses the flat tint fill.
    @available(*, deprecated, message: "Liquid Glass is no longer supported in the menu bar; the pill always uses the tint colour.")
    public func setGlassBackground(_ enabled: Bool) {}

    // MARK: - Native Live Activity

    @available(macOS 27.3, *)
    private var nativeController: NativeLiveActivityController? {
        nativeControllerStorage as? NativeLiveActivityController
    }

    // Starts the native activity if the presentation asks for it and the
    // system allows it. Returns `false` when the pill should be used.
    private func startNativeIfPossible() -> Bool {
        guard presentation == .nativeWhenAvailable, #available(macOS 27.3, *) else { return false }
        guard NativeLiveActivityController.isAvailable else { return false }
        let controller = nativeController ?? NativeLiveActivityController(
            identifier: Bundle.main.bundleIdentifier ?? "MenuBarLiveActivity"
        )
        nativeControllerStorage = controller
        controller.onEndedExternally = { [weak self] in
            // Dismissed by the user or the system: treat it as hidden.
            self?.isVisible = false
            self?.setStatusItemHiddenForNative(false)
        }
        do {
            try controller.start(with: nativeState())
            setStatusItemHiddenForNative(true)
            return true
        } catch {
            Self.logger.error("Native Live Activity unavailable, using the Extended Live Activity: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    // Ends the native activity. Returns `true` if one was running.
    private func endNativeIfRunning() -> Bool {
        guard #available(macOS 27.3, *), let controller = nativeController, controller.isRunning else { return false }
        controller.end()
        setStatusItemHiddenForNative(false)
        return true
    }

    // Hides the status item while the native activity replaces it.
    private func setStatusItemHiddenForNative(_ hidden: Bool) {
        guard statusItemHiddenForNative != hidden else { return }
        statusItemHiddenForNative = hidden
        statusItem.isVisible = !hidden
        if hidden {
            UserDefaults.standard.set(true, forKey: Self.statusItemHiddenDefaultsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.statusItemHiddenDefaultsKey)
        }
    }

    // Forwards the current state to the native activity. Returns `true` if
    // one is running, in which case the pill must not be touched.
    private func updateNativeIfRunning() -> Bool {
        guard #available(macOS 27.3, *), let controller = nativeController, controller.isRunning else { return false }
        controller.update(nativeState())
        return true
    }

    private func nativeState() -> MenuBarLiveActivityAttributes.ContentState {
        let symbolStyle: MenuBarLiveActivityAttributes.SymbolStyle
        switch symbolRendering {
        case .monochrome(let color): symbolStyle = .monochrome(color.map(Self.rgba))
        case .hierarchical(let color): symbolStyle = .hierarchical(Self.rgba(color))
        case .multicolor: symbolStyle = .multicolor
        }
        // Only SF Symbols set by name can be shown by the widget extension;
        // other images fall back to the progress ring there.
        let hasNamedSymbol = symbolImage != nil && symbolName != nil
        return MenuBarLiveActivityAttributes.ContentState(
            name: name,
            progress: Double(progressValue),
            isIndeterminate: isIndeterminate,
            symbolName: hasNamedSymbol ? symbolName : nil,
            symbolAccessibilityDescription: hasNamedSymbol ? symbolImage?.accessibilityDescription : nil,
            symbolStyle: symbolStyle,
            tintColor: Self.rgba(currentTintColor),
            textColor: Self.rgba(style.textColor)
        )
    }

    private static func rgba(_ color: NSColor) -> MenuBarLiveActivityAttributes.RGBA {
        let srgb = color.usingColorSpace(.sRGB) ?? NSColor.white
        return MenuBarLiveActivityAttributes.RGBA(
            red: srgb.redComponent,
            green: srgb.greenComponent,
            blue: srgb.blueComponent,
            alpha: srgb.alphaComponent
        )
    }

    // MARK: - Internal

    // Mirrors name and progress into the button's accessibility
    // attributes and tooltip so the activity stays usable with VoiceOver
    // while the pill replaces the icon.
    private func updateAccessibility() {
        guard let button = statusItem.button, pillContainer != nil else { return }
        button.setAccessibilityLabel(name)
        button.toolTip = name
        if let symbolImage {
            button.setAccessibilityValue(symbolImage.accessibilityDescription)
        } else if isIndeterminate {
            button.setAccessibilityValue(nil)
        } else {
            button.setAccessibilityValue("\(Int((progressValue * 100).rounded())) %")
        }
    }

    // Applies the style's size / weight and the rendering mode to a symbol
    // image. Monochrome keeps the image a template so it is coloured via
    // the image view's `contentTintColor` and multi-layer symbols such as
    // `checkmark.circle.fill` keep their cut-out glyph. The other modes
    // bake their colours into the image.
    private func configuredSymbolImage(_ image: NSImage, rendering: SymbolRendering) -> NSImage {
        var configuration = NSImage.SymbolConfiguration(
            pointSize: symbolPointSize,
            weight: style.symbolWeight
        )
        switch rendering {
        case .monochrome:
            break
        case .hierarchical(let color):
            configuration = configuration.applying(.init(hierarchicalColor: color))
        case .multicolor:
            // Symbols without a multicolor variant come back as a plain
            // black glyph that ignores the tint, so only use the variant
            // when it actually carries colour; otherwise stay monochrome.
            let multicolor = configuration.applying(.preferringMulticolor())
            if let candidate = image.withSymbolConfiguration(multicolor), Self.rendersWithColor(candidate) {
                return candidate
            }
        }
        return image.withSymbolConfiguration(configuration) ?? image
    }

    // Draws the image into a small bitmap and reports whether any visible
    // pixel has chroma. Used to detect whether a multicolor variant exists.
    private static func rendersWithColor(_ image: NSImage) -> Bool {
        let side = 24
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: side,
            pixelsHigh: side,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return false }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()

        for x in 0..<side {
            for y in 0..<side {
                guard let color = rep.colorAt(x: x, y: y), color.alphaComponent > 0.5 else { continue }
                let channels = [color.redComponent, color.greenComponent, color.blueComponent]
                if let hi = channels.max(), let lo = channels.min(), hi - lo > 0.1 {
                    return true
                }
            }
        }
        return false
    }

    // Tint used by the image view. Monochrome is coloured entirely through
    // it; the other modes carry their colours in the image, but the text
    // colour stays set as a fallback for symbols that lack the requested
    // variant and are drawn monochrome by the system.
    private func tintColor(for rendering: SymbolRendering) -> NSColor {
        if case .monochrome(let color) = rendering {
            return color ?? style.textColor
        }
        return style.textColor
    }

    // Crossfades between the ring and the symbol: the outgoing element
    // shrinks and fades while the incoming one grows into place.
    private func crossfadeIndicator(toSymbol: Bool) {
        guard let ringLayer, let symbolLayer = symbolView?.layer else { return }
        let duration = style.symbolAnimationDuration
        animateIndicatorLayer(ringLayer, visible: !toSymbol, duration: duration)
        animateIndicatorLayer(symbolLayer, visible: toSymbol, duration: duration)
    }

    private func animateIndicatorLayer(_ layer: CALayer, visible: Bool, duration: TimeInterval) {
        let targetOpacity: Float = visible ? 1 : 0
        let targetTransform = visible
            ? CATransform3DIdentity
            : Self.centeredScale(Self.indicatorSwapScale, in: layer.bounds)

        // Start from the presentation values so a quick back-and-forth
        // reverses smoothly instead of jumping.
        let presentation = layer.presentation()
        let fromOpacity = presentation?.opacity ?? layer.opacity
        let fromTransform = presentation?.transform ?? layer.transform

        layer.removeAnimation(forKey: "indicator.opacity")
        layer.removeAnimation(forKey: "indicator.transform")
        layer.opacity = targetOpacity
        layer.transform = targetTransform

        guard duration > 0 else { return }

        let opacityAnim = CABasicAnimation(keyPath: "opacity")
        opacityAnim.fromValue = fromOpacity
        opacityAnim.toValue = targetOpacity
        opacityAnim.duration = duration
        opacityAnim.timingFunction = Self.revealTimingFunction

        let transformAnim = CABasicAnimation(keyPath: "transform")
        transformAnim.fromValue = NSValue(caTransform3D: fromTransform)
        transformAnim.toValue = NSValue(caTransform3D: targetTransform)
        transformAnim.duration = duration
        transformAnim.timingFunction = Self.revealTimingFunction

        layer.add(opacityAnim, forKey: "indicator.opacity")
        layer.add(transformAnim, forKey: "indicator.transform")
    }

    // Puts a layer into its resting "hidden" or "shown" state without
    // animating — used when the pill is (re)built.
    private func setIndicatorLayer(_ layer: CALayer, shown: Bool) {
        layer.opacity = shown ? 1 : 0
        layer.transform = shown
            ? CATransform3DIdentity
            : Self.centeredScale(Self.indicatorSwapScale, in: layer.bounds)
    }

    private func saveOriginalStateIfNeeded() {
        // While an icon restore is still pending the saved values below
        // are the authoritative originals — the button itself is empty
        // right now, so re-saving would capture nothing.
        guard pillContainer == nil, !iconRestorePending, !isRebuildingPill, let button = statusItem.button else { return }
        savedImage = button.image
        savedTitle = button.title
        savedLength = statusItem.length
        savedIsBordered = button.isBordered
        savedIsTransparent = button.isTransparent
        savedAccessibilityLabel = button.accessibilityLabel()
        savedToolTip = button.toolTip
    }

    private func restoreIcon() {
        widthDisplayLink?.invalidate()
        widthDisplayLink = nil
        hideTask?.cancel()
        hideTask = nil
        revealTask?.cancel()
        revealTask = nil
        iconRestoreTask?.cancel()
        iconRestoreTask = nil

        guard let button = statusItem.button else { return }
        button.subviews.forEach { $0.removeFromSuperview() }
        button.isBordered = savedIsBordered
        button.isTransparent = savedIsTransparent
        button.setAccessibilityLabel(savedAccessibilityLabel)
        button.setAccessibilityValue(nil)
        button.toolTip = savedToolTip
        statusItem.length = savedLength

        pillContainer = nil
        progressLayer = nil
        trackLayer = nil
        ringLayer = nil
        symbolView = nil
        titleLabel = nil
        widthConstraint = nil

        // Mirror of the show sequence — let the system close the gap
        // while the slot is empty, then put the icon back once the
        // button width has settled.
        iconRestorePending = true
        iconRestoreTask = Task { @MainActor [weak self] in
            let start = CACurrentMediaTime()
            var lastWidth: CGFloat = -1
            var stableSamples = 0
            while !Task.isCancelled {
                let width = self?.statusItem.button?.bounds.width ?? 0
                if abs(width - lastWidth) < 0.5 {
                    stableSamples += 1
                } else {
                    stableSamples = 0
                }
                lastWidth = width
                let elapsed = CACurrentMediaTime() - start
                if stableSamples >= Self.settledSampleCount && elapsed >= Self.minRevealDelay { break }
                if elapsed >= Self.menuBarResizeTimeout { break }
                try? await Task.sleep(for: .milliseconds(16))
            }
            guard let self, !Task.isCancelled else { return }
            self.statusItem.button?.image = self.savedImage
            self.statusItem.button?.title = self.savedTitle
            self.iconRestorePending = false
            self.iconRestoreTask = nil
        }
    }

    private func showPillView() {
        guard let button = statusItem.button else { return }
        widthDisplayLink?.invalidate()
        widthDisplayLink = nil
        hideTask?.cancel()
        hideTask = nil
        // A pending icon restore must not fire into the new pill.
        iconRestoreTask?.cancel()
        iconRestoreTask = nil

        // Caught mid-hide: the container is still attached but fading out.
        // Reverse the transition back to fully visible instead of rebuilding.
        if pillContainer != nil {
            transitionPill(visible: true)
            return
        }

        saveOriginalStateIfNeeded()

        let label = NSTextField(labelWithString: name)
        label.backgroundColor = .clear
        label.textColor = style.textColor
        label.font = titleFont
        label.alignment = .left
        label.sizeToFit()

        let pillWidth = leftPadding + indicatorDiameter + spacing + label.frame.width + rightPadding

        let container = NSView(frame: NSRect(x: 0, y: 0, width: pillWidth, height: pillHeight))
        container.wantsLayer = true
        container.layer?.cornerRadius = pillHeight / 2
        container.layer?.masksToBounds = true
        container.layer?.backgroundColor = currentTintColor.cgColor

        let indicatorFrame = NSRect(
            x: leftPadding,
            y: (pillHeight - indicatorDiameter) / 2,
            width: indicatorDiameter,
            height: indicatorDiameter
        )
        let indicatorView = NSView(frame: indicatorFrame)
        indicatorView.wantsLayer = true

        let center = CGPoint(x: indicatorDiameter / 2, y: indicatorDiameter / 2)
        let radius = (indicatorDiameter - indicatorLineWidth) / 2
        let startAngle = CGFloat.pi
        let endAngle = startAngle - 2 * CGFloat.pi

        let path = CGMutablePath()
        path.addArc(center: center,
                    radius: radius,
                    startAngle: startAngle,
                    endAngle: endAngle,
                    clockwise: true)

        // Explicit bounds + centered anchor so the progress layer can rotate
        // around the indicator's middle during the indeterminate animation.
        let layerBounds = CGRect(x: 0, y: 0, width: indicatorDiameter, height: indicatorDiameter)

        // The ring lives in its own layer so it can be swapped for the
        // symbol as a single unit.
        let ring = CALayer()
        ring.bounds = layerBounds
        ring.position = center
        ring.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        indicatorView.layer?.addSublayer(ring)

        let track = CAShapeLayer()
        track.path = path
        track.strokeColor = style.textColor.withAlphaComponent(0.28).cgColor
        track.fillColor = NSColor.clear.cgColor
        track.lineWidth = indicatorLineWidth
        track.bounds = layerBounds
        track.position = center
        track.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        ring.addSublayer(track)

        let progress = CAShapeLayer()
        progress.path = path
        progress.strokeColor = style.textColor.cgColor
        progress.fillColor = NSColor.clear.cgColor
        progress.lineWidth = indicatorLineWidth
        progress.lineCap = .round
        progress.strokeStart = 0.0
        progress.strokeEnd = isIndeterminate ? style.indeterminateArcLength : progressValue
        progress.bounds = layerBounds
        progress.position = center
        progress.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        ring.addSublayer(progress)

        // Symbol slot on top of the ring, same size, centred glyph.
        let symbol = NSImageView(frame: indicatorView.bounds)
        symbol.wantsLayer = true
        // Glyphs are sized to the slot by the symbol configuration; wider
        // symbols (e.g. triangles) are shrunk so they never overflow it.
        symbol.imageScaling = .scaleProportionallyDown
        symbol.imageAlignment = .alignCenter
        symbol.isEditable = false
        symbol.autoresizingMask = [.width, .height]
        symbol.contentTintColor = tintColor(for: symbolRendering)
        if let symbolImage {
            symbol.image = configuredSymbolImage(symbolImage, rendering: symbolRendering)
        }
        indicatorView.addSubview(symbol)

        // Resting state: exactly one of ring / symbol is visible.
        let showsSymbol = symbolImage != nil
        setIndicatorLayer(ring, shown: !showsSymbol)
        if let symbolLayer = symbol.layer {
            setIndicatorLayer(symbolLayer, shown: showsSymbol)
        }

        label.frame = NSRect(
            x: indicatorFrame.maxX + spacing,
            y: (pillHeight - label.frame.height) / 2,
            width: label.frame.width,
            height: label.frame.height
        )

        container.addSubview(indicatorView)
        container.addSubview(label)

        button.title = ""
        button.image = nil
        button.isBordered = false
        button.isTransparent = true
        button.subviews.forEach { $0.removeFromSuperview() }
        statusItem.length = pillWidth
        attachCentered(container, to: button, width: pillWidth, height: pillHeight)

        pillContainer = container
        progressLayer = progress
        trackLayer = track
        ringLayer = ring
        symbolView = symbol
        titleLabel = label

        // Expose the activity to VoiceOver while the icon is gone.
        updateAccessibility()

        if isIndeterminate {
            startSpin(on: progress)
        }

        // The menu bar animates the status item's width change itself on
        // recent macOS versions and would clip the pill while the gap is
        // still opening. Keep the pill invisible until the gap has fully
        // opened, then settle it in with the same scale + opacity
        // transition used on the way out, so showing mirrors hiding.
        container.alphaValue = 0
        container.layer?.opacity = 0
        container.layer?.transform = Self.centeredScale(Self.pillStartScale, in: container.bounds)

        let grace: TimeInterval
        if #available(macOS 26.0, *) {
            grace = Self.menuBarResizeGracePeriod
        } else {
            grace = 0
        }
        revealTask = Task { @MainActor [weak self] in
            let start = CACurrentMediaTime()
            while !Task.isCancelled {
                let elapsed = CACurrentMediaTime() - start
                let buttonWidth = self?.statusItem.button?.bounds.width ?? 0
                if elapsed >= grace && buttonWidth >= pillWidth - Self.revealWidthSlack { break }
                if elapsed >= Self.menuBarResizeTimeout { break }
                try? await Task.sleep(for: .milliseconds(16))
            }
            guard let self, !Task.isCancelled else { return }
            self.revealTask = nil
            self.transitionPill(visible: true)
        }
    }

    private func hidePillView() {
        widthDisplayLink?.invalidate()
        widthDisplayLink = nil
        hideTask?.cancel()
        revealTask?.cancel()
        revealTask = nil

        guard pillContainer != nil else {
            restoreIcon()
            return
        }

        // Clean up exactly when the fade-out animation finishes instead
        // of sleeping for its nominal duration. The generation counter
        // invalidates the completion if the pill was re-shown (or hidden
        // again) in the meantime.
        hideGeneration &+= 1
        let generation = hideGeneration
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.hideGeneration == generation,
                      !self.isVisible || self.isUsingNativeLiveActivity else { return }
                self.restoreIcon()
            }
        }
        transitionPill(visible: false)
        CATransaction.commit()
    }

    // Apple's "settle" easing curve: long, soft tail that mimics a
    // critically damped spring without overshoot. Used by many system
    // reveals (popovers, sheet pulls, dynamic island content swaps).
    private static let revealTimingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.3, 1.0)
    // Initial / collapsed scale for the show & hide transitions. Subtle
    // enough to feel like a gentle settle rather than an aggressive pop.
    private static let pillStartScale: CGFloat = 0.88
    // Collapsed scale for the ring ↔ symbol swap. A little smaller than the
    // pill's own start scale so the glyph visibly settles into the slot
    // without an aggressive pop.
    private static let indicatorSwapScale: CGFloat = 0.75
    // The macOS 26+ menu bar animates a status item resize over roughly
    // 0.4s. The reveal starts earlier than that on purpose: the pill
    // begins small (``pillStartScale``) and transparent, so the tail end
    // of the gap animation can safely overlap the start of the fade-in
    // without visible clipping — this keeps the blank gap short.
    private static let menuBarResizeGracePeriod: TimeInterval = 0.2
    // Slack allowed on the reported button width before revealing. The
    // scaled-down pill is inset from both edges by more than this, so
    // the gap may still be finishing while the fade-in starts.
    private static let revealWidthSlack: CGFloat = 20
    // Upper bound for waiting on the gap to open, in case the button
    // never reports the requested width.
    private static let menuBarResizeTimeout: TimeInterval = 0.7
    // Minimum wait and the number of consecutive stable width samples
    // used when watching for the gap to finish closing before the icon
    // is put back after a hide.
    private static let minRevealDelay: TimeInterval = 0.1
    private static let settledSampleCount = 2

    /// Composes a transform that scales a layer around the centre of the
    /// given bounds, working around AppKit's bottom-left default anchor on
    /// layer-backed views.
    private static func centeredScale(_ scale: CGFloat, in bounds: CGRect) -> CATransform3D {
        let cx = bounds.midX
        let cy = bounds.midY
        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, cx, cy, 0)
        t = CATransform3DScale(t, scale, scale, 1)
        t = CATransform3DTranslate(t, -cx, -cy, 0)
        return t
    }

    private func transitionPill(visible: Bool) {
        guard let container = pillContainer, let layer = container.layer else { return }

        let duration = style.showHideAnimationDuration
        let targetScale: CGFloat = visible ? 1.0 : Self.pillStartScale
        let targetOpacity: Float = visible ? 1.0 : 0.0
        let targetTransform = Self.centeredScale(targetScale, in: layer.bounds)

        // Capture current presentation values so a mid-flight reversal
        // animates from where we visually are now, not from the model's
        // (final) value.
        let presentation = layer.presentation()
        let fromTransform = presentation?.transform ?? layer.transform
        let fromOpacity = presentation?.opacity ?? layer.opacity

        layer.removeAnimation(forKey: "pill.transform")
        layer.removeAnimation(forKey: "pill.opacity")

        layer.transform = targetTransform
        layer.opacity = targetOpacity
        container.alphaValue = CGFloat(targetOpacity)

        let scaleAnim = CABasicAnimation(keyPath: "transform")
        scaleAnim.fromValue = NSValue(caTransform3D: fromTransform)
        scaleAnim.toValue = NSValue(caTransform3D: targetTransform)
        scaleAnim.duration = duration
        scaleAnim.timingFunction = Self.revealTimingFunction
        scaleAnim.fillMode = .both

        let opacityAnim = CABasicAnimation(keyPath: "opacity")
        opacityAnim.fromValue = fromOpacity
        opacityAnim.toValue = targetOpacity
        opacityAnim.duration = duration
        opacityAnim.timingFunction = Self.revealTimingFunction
        opacityAnim.fillMode = .both

        layer.add(scaleAnim, forKey: "pill.transform")
        layer.add(opacityAnim, forKey: "pill.opacity")
    }

    private func computedPillWidth() -> CGFloat {
        guard let label = titleLabel else { return 0 }
        return leftPadding + indicatorDiameter + spacing + label.frame.width + rightPadding
    }

    private func attachCentered(_ view: NSView, to button: NSStatusBarButton, width: CGFloat, height: CGFloat) {
        view.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(view)
        let widthConst = view.widthAnchor.constraint(equalToConstant: width)
        NSLayoutConstraint.activate([
            view.centerXAnchor.constraint(equalTo: button.centerXAnchor),
            view.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            widthConst,
            view.heightAnchor.constraint(equalToConstant: height)
        ])
        widthConstraint = widthConst
    }

    private func animatePillWidth(to newWidth: CGFloat, duration: TimeInterval? = nil) {
        widthDisplayLink?.invalidate()
        widthDisplayLink = nil

        let startWidth = statusItem.length
        let actualDuration = duration ?? style.widthAnimationDuration

        guard actualDuration > 0, abs(newWidth - startWidth) > 0.5 else {
            statusItem.length = newWidth
            widthConstraint?.constant = newWidth
            return
        }

        // The macOS 26+ menu bar animates length changes itself — driving
        // it per-frame via the display link below would make the system
        // chase every intermediate value. Hand it the final width once
        // and let it run its own animation.
        if #available(macOS 26.0, *) {
            statusItem.length = newWidth
            widthConstraint?.constant = newWidth
            return
        }

        widthAnimStartTime = CACurrentMediaTime()
        widthAnimStartWidth = startWidth
        widthAnimEndWidth = newWidth
        widthAnimDuration = actualDuration

        // On macOS CADisplayLink has to be vended by an NSView/NSWindow/NSScreen
        // so the runtime can keep it in sync with the display the view is on.
        guard let host = statusItem.button else {
            statusItem.length = newWidth
            widthConstraint?.constant = newWidth
            return
        }

        let link = host.displayLink(target: widthLinkProxy, selector: #selector(DisplayLinkProxy.tick))
        link.add(to: .main, forMode: .common)
        widthDisplayLink = link
    }

    private func tickWidthAnimation() {
        let elapsed = CACurrentMediaTime() - widthAnimStartTime
        let t = min(elapsed / widthAnimDuration, 1.0)
        let eased = Self.easeOut(t)
        let w = widthAnimStartWidth + (widthAnimEndWidth - widthAnimStartWidth) * eased
        statusItem.length = w
        widthConstraint?.constant = w
        if t >= 1.0 {
            widthDisplayLink?.invalidate()
            widthDisplayLink = nil
        }
    }

    private static func easeOut(_ t: Double) -> Double {
        let inv = 1 - t
        return 1 - inv * inv * inv
    }

    private func animateStrokeEnd(to value: CGFloat) {
        guard let layer = progressLayer else { return }
        let from = layer.presentation()?.strokeEnd ?? layer.strokeEnd
        layer.removeAnimation(forKey: "strokeEnd")
        let animation = CABasicAnimation(keyPath: "strokeEnd")
        animation.fromValue = from
        animation.toValue = value
        animation.duration = style.progressAnimationDuration
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.strokeEnd = value
        layer.add(animation, forKey: "strokeEnd")
    }

    private func startSpin(on layer: CAShapeLayer) {
        // Shrink the arc to a spinner segment and rotate the layer
        // continuously. The track is a full circle so its appearance is
        // unaffected — only the partial progress arc visibly spins.
        layer.removeAnimation(forKey: "strokeEnd")
        layer.strokeEnd = style.indeterminateArcLength

        let rotation = CABasicAnimation(keyPath: "transform.rotation.z")
        rotation.fromValue = 0
        rotation.toValue = -CGFloat.pi * 2
        rotation.duration = style.indeterminateRotationDuration
        rotation.repeatCount = .infinity
        rotation.isRemovedOnCompletion = false
        layer.add(rotation, forKey: "spin")
    }

    private func stopSpin(on layer: CAShapeLayer) {
        layer.removeAnimation(forKey: "spin")
        animateStrokeEnd(to: progressValue)
    }
}

/// NSObject shim so we can vend an `@objc` selector to `CADisplayLink`
/// without requiring `MenuBarLiveActivity` itself to inherit from NSObject.
@MainActor
private final class DisplayLinkProxy: NSObject {
    var callback: (@MainActor () -> Void)?

    @objc func tick() {
        callback?()
    }
}
