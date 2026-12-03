import Foundation

@MainActor
final class RigGraphCoordinator<Graph> {
    private(set) var current: Graph?
    private var generation: UInt64 = 0

    func replace(
        prepare: () async throws -> Graph,
        install: (Graph, Graph?) throws -> Void
    ) async throws {
        generation &+= 1
        let request = generation
        let candidate: Graph
        do {
            candidate = try await prepare()
        } catch {
            guard generation == request, !Task.isCancelled else { throw CancellationError() }
            throw error
        }

        guard generation == request, !Task.isCancelled else { throw CancellationError() }
        try install(candidate, current)
        current = candidate
    }

    func disconnect(_ remove: (Graph) -> Void) {
        generation &+= 1
        if let current {
            self.current = nil
            remove(current)
        }
    }
}
