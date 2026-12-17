//
//  MenuBarLiveActivityWidget.swift
//  MenuBarLiveActivity
//

import SwiftUI
import WidgetKit
@_exported import MenuBarLiveActivityShared

/// The widget that renders a ``MenuBarLiveActivityAttributes`` activity as a
/// native Live Activity (macOS 27.3+).
///
/// Add it to the `WidgetBundle` of your app's widget extension:
///
/// ```swift
/// import WidgetKit
/// import MenuBarLiveActivityWidget
///
/// @main
/// struct MyWidgets: WidgetBundle {
///     var body: some Widget {
///         MenuBarLiveActivityWidget()
///     }
/// }
/// ```
@available(macOS 27.3, *)
public struct MenuBarLiveActivityWidget: Widget {

    public init() {}

    public var body: some WidgetConfiguration {
        ActivityConfiguration(for: MenuBarLiveActivityAttributes.self) { context in
            HStack(spacing: 10) {
                ActivityIndicatorView(state: context.state, diameter: 28)
                Text(context.state.name)
                    .font(.headline)
                    .foregroundStyle(Color(context.state.textColor))
                Spacer(minLength: 0)
            }
            .padding()
            .activityBackgroundTint(Color(context.state.tintColor))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ActivityIndicatorView(state: context.state, diameter: 28)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.name)
                        .font(.headline)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if context.state.symbolName == nil, !context.state.isIndeterminate {
                        ProgressView(value: context.state.progress)
                            .tint(Color(context.state.tintColor))
                    }
                }
            } compactLeading: {
                ActivityIndicatorView(state: context.state, diameter: 20)
            } compactTrailing: {
                Text(context.state.name)
                    .foregroundStyle(Color(context.state.textColor))
            } minimal: {
                ActivityIndicatorView(state: context.state, diameter: 20)
            }
            .keylineTint(Color(context.state.tintColor))
        }
    }
}

/// Ring, spinner or symbol — the same indicator the Extended Live Activity draws.
@available(macOS 27.3, *)
private struct ActivityIndicatorView: View {
    let state: MenuBarLiveActivityAttributes.ContentState
    let diameter: CGFloat

    var body: some View {
        Group {
            if let symbolName = state.symbolName {
                symbol(named: symbolName)
                    .font(.system(size: diameter * 0.8, weight: .semibold))
                    .accessibilityLabel(state.symbolAccessibilityDescription ?? state.name)
            } else if state.isIndeterminate {
                indeterminateRing
            } else {
                ring
                    .accessibilityLabel(state.name)
                    .accessibilityValue(Text("\(Int((state.progress * 100).rounded())) %"))
            }
        }
        .frame(width: diameter, height: diameter)
    }

    private var ring: some View {
        ring(filled: min(max(state.progress, 0), 1))
    }

    private func ring(filled fraction: Double) -> some View {
        let lineWidth = diameter * 0.175
        let color = Color(state.textColor)
        return ZStack {
            Circle()
                .stroke(color.opacity(0.28), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
    }

    // Live Activities don't run SwiftUI animations; a timer-driven progress
    // view is the only indicator the system animates by itself. The app
    // restarts the cycle, so the ring keeps filling in a loop.
    @ViewBuilder
    private var indeterminateRing: some View {
        if let start = state.indeterminateCycleStart {
            let end = start.addingTimeInterval(MenuBarLiveActivityAttributes.indeterminateCycleDuration)
            ProgressView(timerInterval: start...end, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .progressViewStyle(.circular)
            .tint(Color(state.textColor))
            .accessibilityLabel(state.name)
        } else {
            ring(filled: 0.25)
                .accessibilityLabel(state.name)
        }
    }

    @ViewBuilder
    private func symbol(named name: String) -> some View {
        let image = Image(systemName: name)
        switch state.symbolStyle {
        case .monochrome(let color):
            image.foregroundStyle(Color(color ?? state.textColor))
        case .hierarchical(let color):
            image.symbolRenderingMode(.hierarchical).foregroundStyle(Color(color))
        case .multicolor:
            image.symbolRenderingMode(.multicolor)
        }
    }
}

private extension Color {
    init(_ rgba: MenuBarLiveActivityAttributes.RGBA) {
        self.init(.sRGB, red: rgba.red, green: rgba.green, blue: rgba.blue, opacity: rgba.alpha)
    }
}
