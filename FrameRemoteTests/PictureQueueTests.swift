import XCTest
@testable import FrameRemote

@MainActor
final class PictureQueueTests: XCTestCase {
    /// Work that ends when the test says so.
    @MainActor
    private final class Works {
        private(set) var started: [String] = []
        private(set) var most = 0
        private var open: [String: CheckedContinuation<Void, Never>] = [:]

        func work(_ name: String) async {
            started.append(name)
            await withCheckedContinuation { open[name] = $0 }
        }

        func isOpen(_ name: String) -> Bool { open[name] != nil }
        func end(_ name: String) { open.removeValue(forKey: name)?.resume() }
    }

    private func start(_ name: String, in queue: PictureQueue, _ works: Works, isUrgent: Bool = true, order: Int = 1) async
        -> Task<Void, any Error> {
        let before = queue.waitingCount + queue.runningCount
        let task = Task { try await queue.run(name, isUrgent: isUrgent, order: order) { await works.work(name) } }
        await until { queue.waitingCount + queue.runningCount == before + 1 }
        return task
    }

    func testTwoAtATimeAndTheFirstOrderFirst() async throws {
        let queue = PictureQueue(), works = Works()
        var tasks: [Task<Void, any Error>] = []
        tasks.append(await start("a", in: queue, works))
        tasks.append(await start("b", in: queue, works))
        tasks.append(await start("not in sight", in: queue, works, isUrgent: false, order: 0))
        tasks.append(await start("sharp", in: queue, works, order: 2))
        tasks.append(await start("soft", in: queue, works, order: 1))
        tasks.append(await start("soft, later", in: queue, works, order: 1))
        await until { works.isOpen("a") && works.isOpen("b") }
        XCTAssertEqual(queue.runningCount, 2)

        let rest = ["soft", "soft, later", "sharp", "not in sight"]
        var isRunning = ["a", "b"]
        for next in rest {
            works.end(isRunning.removeFirst())
            await until { works.isOpen(next) }
            XCTAssertEqual(queue.runningCount, 2)
            isRunning.append(next)
        }
        isRunning.forEach { works.end($0) }
        for task in tasks { try await task.value }
        XCTAssertEqual(works.started, ["a", "b"] + rest)
        XCTAssertEqual(queue.runningCount, 0)
    }

    func testWhoeverIsCancelledNeverStarts() async throws {
        let queue = PictureQueue(), works = Works()
        let a = await start("a", in: queue, works), b = await start("b", in: queue, works)
        let gone = await start("gone", in: queue, works), next = await start("next", in: queue, works)
        gone.cancel()
        await until { queue.waitingCount == 1 }
        do {
            try await gone.value
            XCTFail("It was cancelled")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        await until { works.isOpen("a") && works.isOpen("b") }
        works.end("a")
        await until { works.isOpen("next") }
        works.end("b")
        works.end("next")
        for task in [a, b, next] { try await task.value }
        XCTAssertFalse(works.started.contains("gone"))
        XCTAssertEqual(queue.runningCount, 0)
    }

    func testTheSameOneWaitsForItself() async throws {
        let queue = PictureQueue(), works = Works()
        let one = await start("a", in: queue, works)
        await until { works.isOpen("a") }
        let two = await start("a", in: queue, works), other = await start("b", in: queue, works)
        await until { works.isOpen("b") }
        XCTAssertEqual(works.started, ["a", "b"])
        works.end("a")
        await until { works.started.count == 3 && works.isOpen("a") }
        works.end("a")
        works.end("b")
        for task in [one, two, other] { try await task.value }
    }

    func testAFailureMakesRoom() async throws {
        let queue = PictureQueue()
        for _ in 0..<3 {
            do {
                try await queue.run("a", isUrgent: true, order: 0) { throw FrameError.noAnswer }
                XCTFail("It failed")
            } catch {
                XCTAssertEqual(error as? FrameError, .noAnswer)
            }
        }
        XCTAssertEqual(queue.runningCount, 0)
    }
}

extension XCTestCase {
    /// Waits until something has happened on the main actor, five seconds at most.
    @MainActor
    func until(_ isSo: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<5000 {
            if isSo() { return }
            try? await Task.sleep(for: .milliseconds(1))
        }
        XCTFail("It did not happen", file: file, line: line)
    }
}
