import AppKit
import UserNotifications

@testable import MoonRabbit

@MainActor
final class NotificationProbe {
    var active = false
    weak var keyTab: NSWindow?
    var holdAuthorization = false
    private(set) var authorizationCompletion: CheckedContinuation<Void, Never>?
    var holdPost = false
    private(set) var postCompletion: CheckedContinuation<Void, Never>?
    private(set) var authorizationChecks = 0
    private(set) var requested: [UNAuthorizationOptions] = []
    private(set) var posted: [UNNotificationRequest] = []
    private(set) var removed: [String] = []
    private let authorization: UNAuthorizationStatus
    private let permission: @MainActor () async throws -> Bool

    init(
        authorization: UNAuthorizationStatus = .authorized,
        permission: @escaping @MainActor () async throws -> Bool = { true }
    ) {
        self.authorization = authorization
        self.permission = permission
    }

    @discardableResult
    func install(in app: AppFixture) -> TerminalNotificationCenter {
        let center = TerminalNotificationCenter(
            system: .init(
                requestAuthorization: { [self] in
                    requested.append($0)
                    return try await permission()
                },
                authorizationStatus: authorizationStatus,
                add: add,
                remove: { [self] in removed.append(contentsOf: $0) }))
        if keyTab == nil { keyTab = app.delegate.controllers.first?.window }
        let environment = TerminalAttentionEnvironment(
            isApplicationActive: { [self] in active },
            keyWindow: { [self] in keyTab?.tabGroup?.selectedWindow ?? keyTab },
            requestDockAttention: {})
        app.delegate.terminalAttention = environment
        for controller in app.delegate.controllers { controller.terminalAttention = environment }
        app.delegate.installNotifications(using: center)
        return center
    }

    func finishAuthorization() {
        let completion = authorizationCompletion
        authorizationCompletion = nil
        completion?.resume()
    }

    private func authorizationStatus() async -> UNAuthorizationStatus {
        authorizationChecks += 1
        if holdAuthorization {
            await withCheckedContinuation { authorizationCompletion = $0 }
        }
        return authorization
    }

    func finishPost() {
        let completion = postCompletion
        postCompletion = nil
        completion?.resume()
    }

    private func add(_ request: UNNotificationRequest) async {
        if holdPost {
            await withCheckedContinuation { postCompletion = $0 }
        }
        posted.append(request)
    }
}
