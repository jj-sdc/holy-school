import BackgroundTasks
import Foundation

private final class OneShotFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var completed = false

    func tryComplete() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if completed { return false }
        completed = true
        return true
    }
}

final class SessionKeepAliveManager: @unchecked Sendable {
    static let shared = SessionKeepAliveManager()
    static let taskIdentifier = "com.jjsdc.holydiary.keepalive"

    private let lock = NSLock()
    private var isRegistered = false

    private init() {}

    func register() {
        lock.lock()
        let alreadyRegistered = isRegistered
        isRegistered = true
        lock.unlock()

        guard !alreadyRegistered else { return }

        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: Self.taskIdentifier,
            using: nil
        ) { [weak self] task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self?.handleAppRefresh(task: refreshTask)
        }
    }

    func scheduleNextRefresh(after interval: TimeInterval = 4 * 60 * 60) {
        let request = BGAppRefreshTaskRequest(identifier: Self.taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: interval)
        try? BGTaskScheduler.shared.submit(request)
    }

    private func handleAppRefresh(task: BGAppRefreshTask) {
        scheduleNextRefresh()

        let flag = OneShotFlag()

        let work = Task {
            var success = false

            if KeychainManager.shared.hasActiveSessionCookie() {
                success = await MySchoolAPIClient.shared.pingSession()
            }

            if !success && SilentAutoLoginCoordinator.hasStoredCredentials {
                let relogin = await SilentAutoLoginCoordinator.shared.performSilentLoginIfConfigured()
                if relogin == .success {
                    success = await MySchoolAPIClient.shared.pingSession()
                }
            }

            if flag.tryComplete() {
                task.setTaskCompleted(success: success)
            }
        }

        task.expirationHandler = {
            work.cancel()
            if flag.tryComplete() {
                task.setTaskCompleted(success: false)
            }
        }
    }
}