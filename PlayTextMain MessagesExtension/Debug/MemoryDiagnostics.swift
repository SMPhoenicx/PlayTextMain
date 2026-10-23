//
//  MemoryDiagnostics.swift
//  PlayTextMain MessagesExtension
//
//  DEBUG-only checks for the extension's tight memory budget (Phase 6
//  Part C): the headroom left at each activation, and a fault when a screen
//  or scene outlives its teardown. Read them in Console under the "memory"
//  category.
//

#if DEBUG
import Foundation
import os

@MainActor
enum MemoryDiagnostics {

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "PlayText",
                                    category: "memory")

    /// How far the extension is from being killed for memory: the system's
    /// own count of what this process may still allocate. Reads 0 where no
    /// memory limit applies (the simulator), so trust it on a device only.
    static func logAvailable(_ context: String) {
        let megabytes = Double(os_proc_available_memory()) / 1_048_576
        log.notice("\(context, privacy: .public): \(megabytes, format: .fixed(precision: 1)) MB available")
    }

    /// Faults if `object` is still alive a few seconds after its owner let
    /// it go: a retain cycle, or a closure that kept it.
    static func expectRelease(_ object: AnyObject, _ name: String) {
        Task { [weak object] in
            do {
                try await Task.sleep(for: .seconds(3))
            } catch {
                return   // Cancelled: nothing to check.
            }
            guard object != nil else { return }
            log.fault("\(name, privacy: .public) is still alive 3 s after teardown")
        }
    }
}
#endif
