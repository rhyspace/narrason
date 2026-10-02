import Foundation

/// Keep termination out of dialog callbacks and AppKit's terminateLater event loop.
@MainActor
final class AppLifecycle {
    enum Intent: Equatable { case quit, restart }
    enum Choice { case save, discard, cancel }
    private enum State { case idle, queued, prompting, saving, committed }
    private var state = State.idle
    private let isDirty: () -> Bool
    private let isBusy: () -> Bool
    private let save: @MainActor () async -> Bool
    private let discard: () -> Void
    private let present: (Intent, @escaping @MainActor (Choice) -> Void) -> Void
    private let schedule: (@escaping @MainActor () -> Void) -> Void
    private let commit: (Intent) throws -> Void
    private let reportError: (Error) -> Void

    init(isDirty: @escaping () -> Bool, isBusy: @escaping () -> Bool,
         save: @escaping @MainActor () async -> Bool, discard: @escaping () -> Void,
         present: @escaping (Intent, @escaping @MainActor (Choice) -> Void) -> Void,
         schedule: @escaping (@escaping @MainActor () -> Void) -> Void = { work in DispatchQueue.main.async { work() } },
         commit: @escaping (Intent) throws -> Void, reportError: @escaping (Error) -> Void) {
        self.isDirty = isDirty; self.isBusy = isBusy; self.save = save; self.discard = discard
        self.present = present; self.schedule = schedule; self.commit = commit; self.reportError = reportError
    }

    var permitsTermination: Bool { state == .committed }

    func request(_ intent: Intent) {
        guard state == .idle, !isBusy() else { return }
        state = .queued
        schedule { [weak self] in self?.prepare(intent) }
    }

    private func prepare(_ intent: Intent) {
        guard state == .queued else { return }
        guard !isBusy() else { state = .idle; return }
        if !isDirty() { finish(intent); return }
        state = .prompting
        present(intent) { [weak self] choice in
            // Always unwind the sheet's button callback before changing drafts or exiting.
            self?.schedule { [weak self] in self?.resolve(choice, intent: intent) }
        }
    }

    private func resolve(_ choice: Choice, intent: Intent) {
        guard state == .prompting else { return }
        switch choice {
        case .cancel: state = .idle
        case .discard:
            discard()
            queueFinish(intent)
        case .save:
            state = .saving
            Task { [weak self] in
                guard let self else { return }
                if await save() { queueFinish(intent) } else { state = .idle }
            }
        }
    }

    private func queueFinish(_ intent: Intent) {
        state = .queued
        schedule { [weak self] in self?.prepare(intent) }
    }

    private func finish(_ intent: Intent) {
        state = .committed
        do { try commit(intent) }
        catch { state = .idle; reportError(error) }
    }
}
