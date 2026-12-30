#if DEBUG
import AppKit
@MainActor enum SelfTest {
    nonisolated static let folder = ProcessInfo.processInfo.environment["NOVRIN_SELFTEST"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
    static func runIfAsked(_ app: AppDelegate) -> Bool { false }
}
#endif
