import XCTest
@testable import NarrasonMenuBar

@MainActor
final class AppLifecycleTests: XCTestCase {
    @MainActor
    final class Fixture {
        var dirty = true
        var busy = false
        var saveSucceeds = true
        var failCommit = false
        var saves = 0
        var discards = 0
        var errors = 0
        var queue: [@MainActor () -> Void] = []
        var prompts: [AppLifecycle.Intent] = []
        var reply: (@MainActor (AppLifecycle.Choice) -> Void)?
        var commits: [AppLifecycle.Intent] = []
        lazy var lifecycle = AppLifecycle(
            isDirty: { self.dirty }, isBusy: { self.busy },
            save: {
                self.saves += 1
                if self.saveSucceeds { self.dirty = false }
                return self.saveSucceeds
            },
            discard: { self.discards += 1; self.dirty = false },
            present: { intent, reply in self.prompts.append(intent); self.reply = reply },
            schedule: { self.queue.append($0) },
            commit: { intent in
                if self.failCommit { throw NSError(domain: "relaunch", code: 1) }
                self.commits.append(intent)
            }, reportError: { _ in self.errors += 1 }
        )
        func drain() {
            var count = 0
            while !queue.isEmpty {
                count += 1
                precondition(count < 20)
                queue.removeFirst()()
            }
        }
    }

    func testCancelKeepsDraftAndNeverCommitsOrLeavesRestartPending() async {
        let f = Fixture()
        f.lifecycle.request(.restart)
        XCTAssertTrue(f.prompts.isEmpty, "Prompt must wait for the initiating callback to unwind")
        f.drain()
        f.reply?(.cancel)
        XCTAssertTrue(f.commits.isEmpty)
        f.drain()
        XCTAssertTrue(f.dirty)
        XCTAssertEqual(f.discards, 0)
        XCTAssertFalse(f.lifecycle.permitsTermination)
        f.lifecycle.request(.quit)
        f.drain()
        XCTAssertEqual(f.prompts, [.restart, .quit])
        f.reply?(.discard)
        f.drain()
        XCTAssertEqual(f.commits, [.quit], "A cancelled restart cannot leak into a later quit")
    }

    func testDiscardDefersTerminationBeyondSheetCallbackAndApprovesOnlyOnce() async {
        let f = Fixture()
        f.lifecycle.request(.restart)
        f.drain()
        f.lifecycle.request(.restart)
        f.lifecycle.request(.quit)
        XCTAssertEqual(f.prompts, [.restart])
        f.reply?(.discard)
        XCTAssertEqual(f.discards, 0)
        XCTAssertTrue(f.commits.isEmpty)
        XCTAssertFalse(f.lifecycle.permitsTermination)
        f.drain()
        XCTAssertEqual(f.discards, 1)
        XCTAssertEqual(f.commits, [.restart])
        XCTAssertTrue(f.lifecycle.permitsTermination)
        f.reply?(.discard)
        f.drain()
        XCTAssertEqual(f.commits.count, 1)
    }

    func testSaveSuccessCommitsAfterAsyncSaveAndDoesNotPromptAgain() async {
        let f = Fixture()
        f.lifecycle.request(.quit)
        f.drain()
        f.reply?(.save)
        f.drain()
        XCTAssertTrue(f.commits.isEmpty)
        for _ in 0..<10 { await Task.yield() }
        f.drain()
        XCTAssertEqual(f.saves, 1)
        XCTAssertEqual(f.prompts, [.quit])
        XCTAssertEqual(f.commits, [.quit])
    }

    func testSaveFailurePreservesDraftAndAllowsCancelOnNextAttempt() async {
        let f = Fixture()
        f.saveSucceeds = false
        f.lifecycle.request(.restart)
        f.drain()
        f.reply?(.save)
        f.drain()
        for _ in 0..<10 { await Task.yield() }
        f.drain()
        XCTAssertTrue(f.dirty)
        XCTAssertTrue(f.commits.isEmpty)
        XCTAssertFalse(f.lifecycle.permitsTermination)
        f.lifecycle.request(.quit)
        f.drain()
        XCTAssertEqual(f.prompts, [.restart, .quit])
        f.reply?(.cancel)
        f.drain()
        XCTAssertTrue(f.commits.isEmpty)
    }

    func testBusyOperationRejectsExitAndCleanExitIsDeferred() async {
        let f = Fixture()
        f.busy = true
        f.lifecycle.request(.quit)
        XCTAssertTrue(f.queue.isEmpty)
        f.busy = false
        f.dirty = false
        f.lifecycle.request(.quit)
        XCTAssertTrue(f.commits.isEmpty)
        f.drain()
        XCTAssertTrue(f.prompts.isEmpty)
        XCTAssertEqual(f.commits, [.quit])
    }

    func testRelaunchFailureClearsTerminationApprovalAndAllowsRetry() async {
        let f = Fixture()
        f.dirty = false
        f.failCommit = true
        f.lifecycle.request(.restart)
        f.drain()
        XCTAssertEqual(f.errors, 1)
        XCTAssertFalse(f.lifecycle.permitsTermination)
        f.failCommit = false
        f.lifecycle.request(.restart)
        f.drain()
        XCTAssertEqual(f.commits, [.restart])
    }
}
