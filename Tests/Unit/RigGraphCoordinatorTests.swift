import XCTest
@testable import BareAmp

@MainActor
final class RigGraphCoordinatorTests: XCTestCase {
    private struct Prepared: Equatable {
        let amp: String
        let sampleRate: Double
        var level = 1.0
    }

    private enum PreparationError: Error {
        case invalidModel
        case installFailed
    }

    func testLatestPreparationWinsAndUsesPendingValuesAtInstall() async throws {
        let coordinator = RigGraphCoordinator<Prepared>()
        let original = Prepared(amp: "clean", sampleRate: 48_000)
        let outdated = Prepared(amp: "drive", sampleRate: 48_000)
        let latest = Prepared(amp: "bright", sampleRate: 48_000)
        try await coordinator.replace { original } install: { _, _ in }

        let preparing = expectation(description: "Older rig is still preparing")
        var release: CheckedContinuation<Void, Never>?
        let older = Task {
            try await coordinator.replace {
                await withCheckedContinuation { continuation in
                    release = continuation
                    preparing.fulfill()
                }
                return outdated
            } install: { _, _ in
                XCTFail("An older rig reached the live graph")
            }
        }

        await fulfillment(of: [preparing], timeout: 2)
        XCTAssertEqual(coordinator.current, original)

        var audible = original
        var pendingLevel = 1.0
        try await coordinator.replace {
            pendingLevel = 0.5
            return latest
        } install: { candidate, previous in
            XCTAssertEqual(previous, original)
            audible = candidate
            audible.level = pendingLevel
        }

        release?.resume()
        do {
            try await older.value
            XCTFail("Expected the stale preparation to be discarded")
        } catch is CancellationError {
            XCTAssertEqual(coordinator.current, latest)
            XCTAssertEqual(audible.amp, latest.amp)
            XCTAssertEqual(audible.level, 0.5)
        }
    }

    func testPreparationOrInstallFailureRetainsThePreviousRig() async throws {
        let coordinator = RigGraphCoordinator<Prepared>()
        let original = Prepared(amp: "clean", sampleRate: 48_000)
        try await coordinator.replace { original } install: { _, _ in }

        do {
            try await coordinator.replace {
                throw PreparationError.invalidModel
            } install: { _, _ in
                XCTFail("Failed preparation reached install")
            }
            XCTFail("Expected a preparation error")
        } catch PreparationError.invalidModel {}

        do {
            try await coordinator.replace {
                Prepared(amp: "another", sampleRate: 48_000)
            } install: { _, previous in
                XCTAssertEqual(previous, original)
                throw PreparationError.installFailed
            }
            XCTFail("Expected an install error")
        } catch PreparationError.installFailed {}

        XCTAssertEqual(coordinator.current, original)
    }

    func testDisconnectDiscardsPendingWorkAndReconnectionUsesTheNewRate() async throws {
        let coordinator = RigGraphCoordinator<Prepared>()
        let old = Prepared(amp: "clean", sampleRate: 48_000)
        let new = Prepared(amp: "clean", sampleRate: 44_100)
        try await coordinator.replace { old } install: { _, _ in }

        let preparing = expectation(description: "Old-format rig is preparing")
        var release: CheckedContinuation<Void, Never>?
        let pending = Task {
            try await coordinator.replace {
                await withCheckedContinuation { continuation in
                    release = continuation
                    preparing.fulfill()
                }
                return Prepared(amp: "drive", sampleRate: old.sampleRate)
            } install: { _, _ in
                XCTFail("The disconnected route was installed")
            }
        }

        await fulfillment(of: [preparing], timeout: 2)
        coordinator.disconnect { XCTAssertEqual($0, old) }
        XCTAssertNil(coordinator.current)
        try await coordinator.replace { new } install: { candidate, previous in
            XCTAssertNil(previous)
            XCTAssertEqual(candidate.sampleRate, 44_100)
        }

        release?.resume()
        do {
            try await pending.value
            XCTFail("Expected stale route work to be discarded")
        } catch is CancellationError {
            XCTAssertEqual(coordinator.current, new)
        }
    }

    func testOldPreparationErrorAfterReconnectCannotReplaceCurrentGraph() async throws {
        let coordinator = RigGraphCoordinator<Prepared>()
        let preparing = expectation(description: "Old route is preparing")
        var release: CheckedContinuation<Void, Never>?
        let pending = Task {
            try await coordinator.replace {
                await withCheckedContinuation { continuation in
                    release = continuation
                    preparing.fulfill()
                }
                throw PreparationError.invalidModel
            } install: { _, _ in
                XCTFail("Old route reached installation")
            }
        }

        await fulfillment(of: [preparing], timeout: 2)
        coordinator.disconnect { _ in }
        let new = Prepared(amp: "clean", sampleRate: 44_100)
        try await coordinator.replace { new } install: { _, _ in }
        release?.resume()
        do {
            try await pending.value
            XCTFail("An old preparation failure must be discarded")
        } catch is CancellationError {
            XCTAssertEqual(coordinator.current, new)
        }
    }
}
