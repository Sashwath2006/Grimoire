//
//  Persistence.swift
//  Grimoire
//
//  One save policy instead of ~15 independent `try?`-swallowed saves.
//
//  Every one of those discarded its error, so a failed write was invisible:
//  a reading session could be counted in the UI and then silently dropped,
//  and an import could report "Imported 12 of 12" while persisting nothing.
//

import Foundation
import SwiftData
import OSLog

enum Persistence {
    static let log = Logger(subsystem: "com.coretopia.grimoire", category: "persistence")
}

extension ModelContext {

    /// Saves if there is anything to save, logging rather than swallowing
    /// failures. Returns false when the write failed.
    @discardableResult
    func saveChanges(_ operation: StaticString = #function) -> Bool {
        guard hasChanges else { return true }
        do {
            try save()
            return true
        } catch {
            Persistence.log.error(
                "save failed during \(String(describing: operation), privacy: .public): \(error.localizedDescription, privacy: .public)"
            )
            return false
        }
    }
}
