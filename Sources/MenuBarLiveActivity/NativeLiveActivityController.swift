//
//  NativeLiveActivityController.swift
//  MenuBarLiveActivity
//

import Foundation
@preconcurrency import ActivityKit
import MenuBarLiveActivityShared

/// Drives one native Live Activity through ActivityKit (macOS 27.3+).
///
/// Updates are coalesced: while one `update` is in flight only the most
/// recent state is kept, so high-frequency calls such as slider-driven
/// progress never queue up.
@available(macOS 27.3, *)
@MainActor
final class NativeLiveActivityController {

    typealias State = MenuBarLiveActivityAttributes.ContentState

    private let attributes: MenuBarLiveActivityAttributes
    private var activity: Activity<MenuBarLiveActivityAttributes>?
    private var pendingState: State?
    private var isSending = false
    private var stateObserver: Task<Void, Never>?
    // Latest state from the activity, re-sent to restart the
    // indeterminate cycle.
    private var currentState: State?
    private var cycleStart: Date?
    private var cycleTask: Task<Void, Never>?

    /// Called when the system or the user ends the activity.
    var onEndedExternally: (() -> Void)?

    init(identifier: String) {
        self.attributes = MenuBarLiveActivityAttributes(identifier: identifier)
    }

    /// Whether native Live Activities can be used by this process: macOS
    /// 27.3+, `NSSupportsLiveActivities` in the app's Info.plist and Live
    /// Activities not disabled by the user.
    static var isAvailable: Bool {
        guard Bundle.main.object(forInfoDictionaryKey: "NSSupportsLiveActivities") as? Bool == true else {
            return false
        }
        return ActivityAuthorizationInfo().areActivitiesEnabled
    }

    var isRunning: Bool { activity != nil }

    /// Requests the activity. Throws if the system refuses it, for example
    /// because the app has no widget extension providing the UI.
    func start(with state: State) throws {
        guard activity == nil else {
            update(state)
            return
        }
        endLeftoverActivities()
        currentState = state
        let activity: Activity<MenuBarLiveActivityAttributes>
        do {
            activity = try Activity.request(
                attributes: attributes,
                content: ActivityContent(state: stamped(state), staleDate: nil)
            )
        } catch {
            stopCycle()
            currentState = nil
            throw error
        }
        self.activity = activity
        observeState(of: activity)
    }

    func update(_ state: State) {
        guard activity != nil else { return }
        currentState = state
        send(stamped(state))
    }

    private func send(_ state: State) {
        pendingState = state
        guard !isSending else { return }
        isSending = true
        Task { [weak self] in
            await self?.sendPendingStates()
        }
    }

    func end() {
        stateObserver?.cancel()
        stateObserver = nil
        stopCycle()
        pendingState = nil
        guard let activity else { return }
        self.activity = nil
        Task {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    // Adds the indeterminate cycle start and keeps the cycle loop running
    // while the state is indeterminate.
    private func stamped(_ state: State) -> State {
        guard state.isIndeterminate, state.symbolName == nil else {
            stopCycle()
            return state
        }
        if cycleTask == nil { startCycle() }
        var state = state
        state.indeterminateCycleStart = cycleStart
        return state
    }

    private func startCycle() {
        cycleStart = Date()
        let duration = MenuBarLiveActivityAttributes.indeterminateCycleDuration
        cycleTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(duration))
                guard let self, !Task.isCancelled, var state = self.currentState else { return }
                self.cycleStart = Date()
                state.indeterminateCycleStart = self.cycleStart
                self.send(state)
            }
        }
    }

    private func stopCycle() {
        cycleTask?.cancel()
        cycleTask = nil
        cycleStart = nil
    }

    private func sendPendingStates() async {
        while let state = pendingState, let activity {
            pendingState = nil
            await activity.update(ActivityContent(state: state, staleDate: nil))
        }
        isSending = false
    }

    // Activities outlive the process, so one left behind by a previous run
    // (crash, force quit) would otherwise sit next to the new one.
    private func endLeftoverActivities() {
        for leftover in Activity<MenuBarLiveActivityAttributes>.activities
        where leftover.attributes.identifier == attributes.identifier {
            Task {
                await leftover.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    private func observeState(of activity: Activity<MenuBarLiveActivityAttributes>) {
        stateObserver?.cancel()
        stateObserver = Task { [weak self] in
            for await state in activity.activityStateUpdates {
                guard state == .ended || state == .dismissed else { continue }
                guard let self, self.activity?.id == activity.id else { return }
                self.activity = nil
                self.pendingState = nil
                self.stopCycle()
                self.onEndedExternally?()
                return
            }
        }
    }
}
