// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import UserNotifications

struct AttentionNotice: Sendable {
    let id = UUID()
    let paneID: UUID
    let kind: TerminalTabIndicator
}

@MainActor
final class AttentionNotificationCenter: NSObject, UNUserNotificationCenterDelegate {
    struct SystemCalls {
        let requestAuthorization: (UNAuthorizationOptions) async throws -> Bool
        let authorizationStatus: () async -> UNAuthorizationStatus
        let add: (UNNotificationRequest) async throws -> Void
        let remove: ([String]) -> Void
    }

    private nonisolated static let paneKey = "paneID"
    private let system: SystemCalls
    var openPane: (@MainActor (UUID) -> Void)?

    override convenience init() {
        let center = UNUserNotificationCenter.current()
        self.init(
            system: SystemCalls(
                requestAuthorization: center.requestAuthorization(options:),
                authorizationStatus: { await center.notificationSettings().authorizationStatus },
                add: center.add,
                remove: { identifiers in
                    center.removePendingNotificationRequests(withIdentifiers: identifiers)
                    center.removeDeliveredNotifications(withIdentifiers: identifiers)
                }))
    }

    init(system: SystemCalls) { self.system = system }

    func registerForSystemResponses() {
        UNUserNotificationCenter.current().delegate = self
    }

    func requestAuthorization() async -> Result<Bool, any Error> {
        do {
            return .success(try await system.requestAuthorization([.alert]))
        } catch {
            return .failure(error)
        }
    }

    func isAuthorized() async -> Bool {
        await system.authorizationStatus() == .authorized
    }

    func post(_ notice: AttentionNotice) async throws {
        let content = UNMutableNotificationContent()
        content.title = notice.kind.label
        content.userInfo = [Self.paneKey: notice.paneID.uuidString]
        try await system.add(
            UNNotificationRequest(identifier: notice.id.uuidString, content: content, trigger: nil))
    }

    func remove(_ id: UUID) {
        system.remove([id.uuidString])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let paneID = response.notification.request.content.userInfo[Self.paneKey] as? String
        await receive(action: response.actionIdentifier, paneID: paneID)
    }

    func receive(action: String, paneID: String?) {
        guard action == UNNotificationDefaultActionIdentifier,
            let paneID, let id = UUID(uuidString: paneID)
        else { return }
        openPane?(id)
    }
}

@MainActor
final class TerminalAttentionNotifications {
    private struct Delivery {
        let id: UUID
        let task: Task<Void, Never>
    }

    private struct Observation {
        let episode: UInt64
        let delivery: Delivery?
    }

    private let center: AttentionNotificationCenter
    private let isActive: @MainActor () -> Bool
    private var activation: UInt64 = 0
    private var authorization: Task<Void, Never>?
    private var observations: [UUID: [TerminalTabIndicator: Observation]] = [:]

    init(center: AttentionNotificationCenter, isActive: @escaping @MainActor () -> Bool) {
        self.center = center
        self.isActive = isActive
    }

    func requestPermission(reply: @escaping @MainActor (Result<Bool, any Error>) -> Void) {
        guard authorization == nil else { return }
        authorization = Task { [weak self, center] in
            guard !Task.isCancelled else { return }
            let result = await center.requestAuthorization()
            guard let self, !Task.isCancelled else { return }
            authorization = nil
            reply(result)
        }
    }

    func didBecomeActive() { activation &+= 1 }

    func observe(_ pane: TerminalPane) {
        let id = pane.notificationID
        let episodes = pane.attentionEpisodes
        var current = observations[id] ?? [:]
        // Sample AppKit when the main actor applies the latest terminal attention update.
        let inBackground = !episodes.isEmpty && !isActive()
        for kind in TerminalTabIndicator.allCases {
            let previous = current[kind]
            let episode = episodes[kind]
            guard previous?.episode != episode else { continue }
            cancel(previous?.delivery)
            if let episode {
                let delivery = inBackground ? enqueue(kind, episode: episode, for: pane) : nil
                current[kind] = Observation(episode: episode, delivery: delivery)
            } else {
                current[kind] = nil
            }
        }
        observations[id] = current.isEmpty ? nil : current
    }

    func stop() {
        authorization?.cancel()
        authorization = nil
        for slots in observations.values {
            for observation in slots.values { cancel(observation.delivery) }
        }
        observations.removeAll()
    }

    private func enqueue(_ kind: TerminalTabIndicator, episode: UInt64, for pane: TerminalPane)
        -> Delivery
    {
        let notice = AttentionNotice(paneID: pane.notificationID, kind: kind)
        let generation = activation
        let isCurrent = { [weak self, weak pane] in
            guard let self else { return false }
            return !Task.isCancelled && activation == generation && !isActive()
                && pane?.attentionEpisodes[kind] == episode
        }
        let task = Task { [center] in
            guard isCurrent(), await center.isAuthorized(), isCurrent(),
                (try? await center.post(notice)) != nil
            else { return }
            if !isCurrent() { center.remove(notice.id) }
        }
        return Delivery(id: notice.id, task: task)
    }

    private func cancel(_ delivery: Delivery?) {
        guard let delivery else { return }
        delivery.task.cancel()
        center.remove(delivery.id)
    }
}
