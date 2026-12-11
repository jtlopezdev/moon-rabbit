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
