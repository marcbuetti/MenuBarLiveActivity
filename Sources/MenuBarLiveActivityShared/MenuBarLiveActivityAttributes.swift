//
//  MenuBarLiveActivityAttributes.swift
//  MenuBarLiveActivity
//

import Foundation
@preconcurrency import ActivityKit

/// Activity attributes used when a ``MenuBarLiveActivity`` is presented as a
/// native Live Activity (macOS 27.3+).
///
/// The app and its widget extension must agree on this type, which is why it
/// lives in its own module that both `MenuBarLiveActivity` and
/// `MenuBarLiveActivityWidget` re-export. You normally never create it
/// yourself — the activity builds it from its current state.
public struct MenuBarLiveActivityAttributes: Codable, Hashable, Sendable {

    /// A colour in the sRGB colour space, encodable for ActivityKit.
    public struct RGBA: Codable, Hashable, Sendable {
        public var red: Double
        public var green: Double
        public var blue: Double
        public var alpha: Double

        public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
            self.red = red
            self.green = green
            self.blue = blue
            self.alpha = alpha
        }
    }

    /// Encodable mirror of `MenuBarLiveActivity.SymbolRendering`.
    public enum SymbolStyle: Codable, Hashable, Sendable {
        case monochrome(RGBA?)
        case hierarchical(RGBA)
        case multicolor
    }

    /// The dynamic part of the activity, sent with every update.
    public struct ContentState: Codable, Hashable, Sendable {
        /// Title shown next to the indicator.
        public var name: String
        /// Determinate progress in `0.0…1.0`.
        public var progress: Double
        /// Whether the indicator shows a spinner instead of the progress value.
        public var isIndeterminate: Bool
        /// Start of the current indeterminate animation cycle. Live
        /// Activities can't run their own animations, so the indeterminate
        /// ring is a system-driven timer ring that fills over
        /// ``MenuBarLiveActivityAttributes/indeterminateCycleDuration`` and
        /// is restarted by the app for every cycle.
        public var indeterminateCycleStart: Date?
        /// SF Symbol shown instead of the progress ring, if any.
        public var symbolName: String?
        /// Spoken description of the symbol.
        public var symbolAccessibilityDescription: String?
        /// Colouring of the symbol.
        public var symbolStyle: SymbolStyle
        /// Accent colour of the activity.
        public var tintColor: RGBA
        /// Colour of the ring and the text.
        public var textColor: RGBA

        public init(
            name: String,
            progress: Double,
            isIndeterminate: Bool,
            indeterminateCycleStart: Date? = nil,
            symbolName: String?,
            symbolAccessibilityDescription: String?,
            symbolStyle: SymbolStyle,
            tintColor: RGBA,
            textColor: RGBA
        ) {
            self.name = name
            self.progress = progress
            self.isIndeterminate = isIndeterminate
            self.indeterminateCycleStart = indeterminateCycleStart
            self.symbolName = symbolName
            self.symbolAccessibilityDescription = symbolAccessibilityDescription
            self.symbolStyle = symbolStyle
            self.tintColor = tintColor
            self.textColor = textColor
        }
    }

    /// Length of one indeterminate animation cycle, see
    /// ``ContentState/indeterminateCycleStart``.
    public static let indeterminateCycleDuration: TimeInterval = 1.5

    /// Identifies the activity; one live activity runs per identifier.
    public var identifier: String

    public init(identifier: String) {
        self.identifier = identifier
    }
}

@available(macOS 27.3, *)
extension MenuBarLiveActivityAttributes: ActivityAttributes {}
