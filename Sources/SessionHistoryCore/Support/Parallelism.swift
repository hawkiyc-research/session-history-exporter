import Foundation

/// Decides how many files / threads are parsed at the same time.
///
/// Default: all active cores minus a reserve (6) kept free for everyday use.
/// Override with environment variables:
///   SESSION_EXPORTER_WORKERS=<n>          exact worker count
///   SESSION_EXPORTER_RESERVED_CORES=<n>   cores to keep free (default 6)
public struct ParallelismConfig: Sendable, Equatable {
    public static let workersVariable = "SESSION_EXPORTER_WORKERS"
    public static let reservedCoresVariable = "SESSION_EXPORTER_RESERVED_CORES"
    public static let defaultReservedCores = 6

    public let workerCount: Int

    public init(workerCount: Int) {
        self.workerCount = max(1, workerCount)
    }

    public static func current(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        activeCores: Int = ProcessInfo.processInfo.activeProcessorCount
    ) -> ParallelismConfig {
        if let raw = environment[workersVariable], let workers = Int(raw), workers > 0 {
            return ParallelismConfig(workerCount: workers)
        }
        let reserved = environment[reservedCoresVariable].flatMap(Int.init) ?? defaultReservedCores
        return ParallelismConfig(workerCount: activeCores - max(0, reserved))
    }
}

/// Maps `items` concurrently with at most `limit` tasks in flight and returns the
/// results in input order. The sliding window gives backpressure: a new task starts
/// only after one finishes, so memory stays bounded by `limit` in-flight results.
func concurrentMap<Item: Sendable, Result: Sendable>(
    _ items: [Item],
    limit: Int,
    _ transform: @escaping @Sendable (Item) async throws -> Result
) async throws -> [Result] {
    guard !items.isEmpty else { return [] }
    let width = max(1, min(limit, items.count))
    var results = [Result?](repeating: nil, count: items.count)

    try await withThrowingTaskGroup(of: (Int, Result).self) { group in
        var nextIndex = 0
        for _ in 0..<width {
            let index = nextIndex
            let item = items[index]
            group.addTask { (index, try await transform(item)) }
            nextIndex += 1
        }
        while let (index, value) = try await group.next() {
            results[index] = value
            if nextIndex < items.count {
                let index = nextIndex
                let item = items[index]
                group.addTask { (index, try await transform(item)) }
                nextIndex += 1
            }
        }
    }
    return results.map { $0! }
}
