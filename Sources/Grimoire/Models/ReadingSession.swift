//
//  ReadingSession.swift
//  Grimoire
//

import Foundation
import SwiftData

@Model
final class ReadingSession {

    @Attribute(.unique) var id: UUID

    var startTime: Date
    var durationSeconds: TimeInterval
    var pagesTurned: Int

    var book: Book?

    init(
        id: UUID = UUID(),
        startTime: Date = .now,
        durationSeconds: TimeInterval = 0,
        pagesTurned: Int = 0,
        book: Book? = nil
    ) {
        self.id = id
        self.startTime = startTime
        self.durationSeconds = durationSeconds
        self.pagesTurned = pagesTurned
        self.book = book
    }

    /// Calendar day the session began — handy for Phase 2 analytics grouping.
    var day: Date {
        Calendar.current.startOfDay(for: startTime)
    }

    var durationMinutes: Double { durationSeconds / 60.0 }
}
