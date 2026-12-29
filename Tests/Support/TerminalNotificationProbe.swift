import AppKit
import UserNotifications

@testable import MoonRabbit

@MainActor
final class NotificationProbe {
    var active = false
    weak var keyTab: NSWindow?
    let authorizations = NotificationGate()
    let posts = NotificationGate()
    var postError: (any Error)?
    private(set) var postAttempts = 0
    private(set) var authorizationChecks = 0
    private(set) var requested: [UNAuthorizationOptions] = []
    private(set) var posted: [UNNotificationRequest] = []
    private(set) var removed: [String] = []
    var authorization: UNAuthorizationStatus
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
        install(in: app.delegate)
    }

    @discardableResult
    func install(in delegate: TerminalApplicationDelegate) -> TerminalNotificationCenter {
        let center = TerminalNotificationCenter(
            system: .init(
                requestAuthorization: { [self] in
                    requested.append($0)
                    return try await permission()
                },
                authorizationStatus: authorizationStatus,
                add: add,
                remove: { [self] in removed.append(contentsOf: $0) }))
        if keyTab == nil { keyTab = delegate.controllers.first?.window }
        let environment = TerminalAttentionEnvironment(
            isApplicationActive: { [self] in active },
            keyWindow: { [self] in keyTab?.tabGroup?.selectedWindow ?? keyTab },
            requestDockAttention: {})
        delegate.terminalAttention = environment
        for controller in delegate.controllers { controller.terminalAttention = environment }
        delegate.installNotifications(using: center)
        return center
    }

    private func authorizationStatus() async -> UNAuthorizationStatus {
        authorizationChecks += 1
        await authorizations.waitIfHeld()
        return authorization
    }

    private func add(_ request: UNNotificationRequest) async throws {
        postAttempts += 1
        await posts.waitIfHeld()
        if let postError { throw postError }
        posted.append(request)
    }
}

@MainActor
final class NotificationGate {
    var isHolding = false
    private(set) var resumed = 0
    private(set) var cancelled = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []
    var count: Int { waiters.count }

    func waitIfHeld() async {
        guard isHolding else { return }
        await withCheckedContinuation { waiters.append($0) }
        resumed += 1
        if Task.isCancelled { cancelled += 1 }
    }

    func resumeOne(last: Bool) {
        let waiter = last ? waiters.removeLast() : waiters.removeFirst()
        waiter.resume()
    }

    func releaseAll() {
        isHolding = false
        while let waiter = waiters.popLast() { waiter.resume() }
    }
}
