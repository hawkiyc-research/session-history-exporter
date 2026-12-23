import Darwin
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

    /// A full conversation can contain hundreds of MB of text, plus the decoded
    /// objects, sub-agents and encoded output. Budget 1 GiB per concurrent reader,
    /// keeping half of available RAM free and limiting local disk contention.
    static let bytesPerReader = 1 << 30
    static let maxConcurrentReaders = 3
    @TaskLocal static var readingBatch = false

    func batchWidth(availableBytes: Int = availableMemory()) -> Int {
        max(1, min(workerCount, Self.maxConcurrentReaders, availableBytes / 2 / Self.bytesPerReader))
    }

    static func availableMemory() -> Int {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: stats) / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return 0 }
        return (Int(stats.free_count) + Int(stats.inactive_count)) * Int(getpagesize())
    }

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
    // During a batch the outer tasks already own the reader budget. Do not
    // multiply it by each parser's sub-agent and JSON decoding workers.
    let width = ParallelismConfig.readingBatch ? 1 : max(1, min(limit, items.count))
    if width == 1 {
        var output: [Result] = []
        for item in items {
            try Task.checkCancellation()
            output.append(try await transform(item))
        }
        return output
    }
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
            try Task.checkCancellation()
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
