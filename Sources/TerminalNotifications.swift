// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import UserNotifications

@MainActor
final class TerminalNotificationCenter: NSObject, UNUserNotificationCenterDelegate {
    struct SystemCalls {
        let requestAuthorization: (UNAuthorizationOptions) async throws -> Bool
        let authorizationStatus: () async -> UNAuthorizationStatus
        let add: (UNNotificationRequest) async throws -> Void
        let remove: ([String]) -> Void
    }

    private let system: SystemCalls
    var openPane: (@MainActor (UUID) -> Void)?
    var canPresentTerminalMessage: (@MainActor (UUID, UUID) -> Bool)?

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

    func post(_ notice: TerminalNotice) async throws {
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body
        content.userInfo = notice.metadata
        try await system.add(
            UNNotificationRequest(identifier: notice.id.uuidString, content: content, trigger: nil))
    }

    func remove(_ id: UUID) {
        system.remove([id.uuidString])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let paneID =
            response.notification.request.content.userInfo[TerminalNotice.paneKey] as? String
        await receive(action: response.actionIdentifier, paneID: paneID)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let source = TerminalNotice.terminalMessageSource(in: notification.request.content.userInfo)
        return await presentationOptions(for: source)
    }

    func presentationOptions(for source: (paneID: UUID, token: UUID)?)
        -> UNNotificationPresentationOptions
    {
        guard let source, canPresentTerminalMessage?(source.paneID, source.token) == true else {
            return []
        }
        return [.banner, .list]
    }

    func receive(action: String, paneID: String?) {
        guard action == UNNotificationDefaultActionIdentifier,
            let paneID, let id = UUID(uuidString: paneID)
        else { return }
        openPane?(id)
    }
}

@MainActor
final class TerminalNotifications {
    private struct Delivery {
        let id: UUID
        let task: Task<Void, Never>
    }

    private struct Observation {
        let episode: UInt64
        let delivery: Delivery?
    }

    private let center: TerminalNotificationCenter
    private let isActive: @MainActor () -> Bool
    private var activation: UInt64 = 0
    private var authorization: Task<Void, Never>?
    private var observations: [UUID: [TerminalTabIndicator: Observation]] = [:]
    // Posted messages belong to Notification Center. Retain only in-flight requests.
    private var pendingMessages: [UUID: [UUID: Delivery]] = [:]

    init(center: TerminalNotificationCenter, isActive: @escaping @MainActor () -> Bool) {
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

    func attentionChanged(in pane: TerminalPane, presentation: TerminalAttentionPresentation) {
        let id = pane.notificationID
        let episodes = pane.attentionEpisodes
        var current = observations[id] ?? [:]
        // Sample AppKit when the main actor applies the latest terminal attention update.
        let inBackground = !episodes.isEmpty && !isActive()
        for kind in TerminalTabIndicator.allCases {
            let previous = current[kind]
            switch AttentionNotificationChange.reconcile(
                from: previous?.episode, to: episodes[kind], inBackground: inBackground)
            {
            case .unchanged: continue
            case .clear:
                cancel(previous?.delivery)
                current[kind] = nil
            case .observe(let episode, let deliver):
                cancel(previous?.delivery)
                let delivery =
                    deliver
                    ? enqueue(kind, episode: episode, for: pane, presentation: presentation) : nil
                current[kind] = Observation(episode: episode, delivery: delivery)
            }
        }
        observations[id] = current.isEmpty ? nil : current
        if pane.session.isClosed { cancelMessages(for: id) }
    }

    func stop() {
        authorization?.cancel()
        authorization = nil
        for slots in observations.values {
            for observation in slots.values { cancel(observation.delivery) }
        }
        observations.removeAll()
        for paneID in pendingMessages.keys { cancelMessages(for: paneID) }
    }

    private func enqueue(
        _ kind: TerminalTabIndicator, episode: UInt64, for pane: TerminalPane,
        presentation: TerminalAttentionPresentation
    ) -> Delivery {
        let notice = pane.attentionNotice(for: kind, presentation: presentation)
        let generation = activation
        return enqueue(
            notice,
            isRelevant: { [weak self, weak pane] in
                guard let self else { return false }
                return activation == generation && !isActive()
                    && pane?.attentionEpisodes[kind] == episode
            })
    }

    func request(_ message: TerminalNotificationMessage, from pane: TerminalPane) {
        // A visit invalidates old reports, but suspended system calls still occupy their slots.
        let pending = pendingMessages[pane.notificationID]?.count ?? 0
        guard TerminalNotificationMessage.hasCapacity(pending: pending),
            let exposure = sourceExposure(of: pane), exposure != .viewed
        else { return }
        let token = pane.unviewedNotificationToken()
        let notice = TerminalNotice(
            paneID: pane.notificationID, title: message.title, body: message.body,
            terminalToken: token)
        let delivery = enqueue(
            notice,
            isRelevant: { [weak self, weak pane] in
                self?.canPresentMessage(in: pane, token: token) == true
            },
            onFinish: { [weak self] in self?.forgetMessage(notice) })
        pendingMessages[notice.paneID, default: [:]][notice.id] = delivery
    }

    func canPresentMessage(in pane: TerminalPane?, token: UUID) -> Bool {
        guard let pane, pane.terminalNotificationToken == token,
            let exposure = sourceExposure(of: pane)
        else { return false }
        return exposure != .viewed
    }

    private func sourceExposure(of pane: TerminalPane) -> TerminalPaneExposure? {
        guard !pane.session.isClosed else { return nil }
        let controller = pane.view.window?.windowController as? TerminalWindowController
        return controller?.exposure(of: pane)
    }

    private func forgetMessage(_ notice: TerminalNotice) {
        pendingMessages[notice.paneID]?[notice.id] = nil
        if pendingMessages[notice.paneID]?.isEmpty == true { pendingMessages[notice.paneID] = nil }
    }

    private func cancelMessages(for paneID: UUID) {
        guard let deliveries = pendingMessages.removeValue(forKey: paneID) else { return }
        for delivery in deliveries.values { cancel(delivery) }
    }

    private func enqueue(
        _ notice: TerminalNotice, isRelevant: @escaping @MainActor () -> Bool,
        onFinish: (@MainActor () -> Void)? = nil
    ) -> Delivery {
        let isCurrent = { !Task.isCancelled && isRelevant() }
        let task = Task { [center] in
            defer { onFinish?() }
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
