//
//  AchievementEngine.swift
//  Grimoire
//
//  Evaluates milestone progress from live library data. Nothing is incremented
//  by hand — every value is recomputed from Book / ReadingSession / Bookmark,
//  so the badges stay correct even after deletions or re-imports.
//

import Foundation
import SwiftData

// MARK: - Stats

struct LibraryStats {
    var totalBooks: Int = 0
    var finishedBooks: Int = 0
    var totalSecondsRead: TimeInterval = 0
    var bookmarkCount: Int = 0
    var sessionCount: Int = 0
    var streakDays: Int = 0
    var nightSessions: Int = 0
    var longestSessionSeconds: TimeInterval = 0

    var hoursRead: Double { totalSecondsRead / 3600 }

    var averageSessionMinutes: Double {
        guard sessionCount > 0 else { return 0 }
        return (totalSecondsRead / Double(sessionCount)) / 60
    }
}

// MARK: - Definition

struct AchievementDefinition {
    let identifier: String
    let title: String
    let detail: String
    let symbolName: String
    let target: Int
    /// Current progress derived from live stats.
    let progress: @Sendable (LibraryStats) -> Int
}

// MARK: - Engine

@MainActor
enum AchievementEngine {

    static let definitions: [AchievementDefinition] = [
        AchievementDefinition(
            identifier: "first_finish",
            title: "First Finish",
            detail: "Finish your first book.",
            symbolName: "flag.checkered",
            target: 1,
            progress: { $0.finishedBooks }
        ),
        AchievementDefinition(
            identifier: "night_owl",
            title: "Night Owl",
            detail: "Read a session starting between midnight and 4 AM.",
            symbolName: "moon.stars.fill",
            target: 1,
            progress: { $0.nightSessions }
        ),
        AchievementDefinition(
            identifier: "streak_7",
            title: "Seven-Day Streak",
            detail: "Read on seven consecutive days.",
            symbolName: "flame.fill",
            target: 7,
            progress: { $0.streakDays }
        ),
        AchievementDefinition(
            identifier: "bookmarks_100",
            title: "Annotator",
            detail: "Save 100 bookmarks.",
            symbolName: "bookmark.fill",
            target: 100,
            progress: { $0.bookmarkCount }
        ),
        AchievementDefinition(
            identifier: "finish_10",
            title: "Shelf Builder",
            detail: "Finish ten books.",
            symbolName: "books.vertical.fill",
            target: 10,
            progress: { $0.finishedBooks }
        ),
        AchievementDefinition(
            identifier: "hours_50",
            title: "Deep Reader",
            detail: "Read for fifty hours.",
            symbolName: "hourglass",
            target: 50,
            progress: { Int($0.hoursRead) }
        ),
        AchievementDefinition(
            identifier: "marathon",
            title: "Marathon",
            detail: "Read for 90 minutes in one sitting.",
            symbolName: "figure.run",
            target: 90,
            progress: { Int($0.longestSessionSeconds / 60) }
        ),
        AchievementDefinition(
            identifier: "library_25",
            title: "Collector",
            detail: "Import twenty-five books.",
            symbolName: "square.stack.3d.up.fill",
            target: 25,
            progress: { $0.totalBooks }
        )
    ]

    /// Definition order, built once rather than per sort call.
    static let definitionOrder: [String: Int] = Dictionary(
        uniqueKeysWithValues: definitions.enumerated().map { ($0.element.identifier, $0.offset) }
    )

    /// Canonical milestone ordering: unlocked first, then definition order.
    /// Previously re-implemented (divergently) in two views.
    static func ordered(_ achievements: [Achievement]) -> [Achievement] {
        achievements.sorted { lhs, rhs in
            if lhs.isUnlocked != rhs.isUnlocked { return lhs.isUnlocked }
            return (definitionOrder[lhs.identifier] ?? .max) < (definitionOrder[rhs.identifier] ?? .max)
        }
    }

    // MARK: Stats

    static func computeStats(in context: ModelContext) -> LibraryStats {
        var stats = LibraryStats()

        let books = (try? context.fetch(FetchDescriptor<Book>())) ?? []
        let sessions = (try? context.fetch(FetchDescriptor<ReadingSession>())) ?? []
        let bookmarks = (try? context.fetch(FetchDescriptor<Bookmark>())) ?? []

        stats.totalBooks = books.count
        stats.finishedBooks = books.filter { $0.status == .finished }.count
        stats.bookmarkCount = bookmarks.count
        stats.sessionCount = sessions.count
        stats.totalSecondsRead = sessions.reduce(0) { $0 + $1.durationSeconds }
        stats.longestSessionSeconds = sessions.map(\.durationSeconds).max() ?? 0

        let calendar = Calendar.current
        stats.nightSessions = sessions.filter {
            let hour = calendar.component(.hour, from: $0.startTime)
            return hour < 4
        }.count

        stats.streakDays = currentStreak(from: sessions, calendar: calendar)
        return stats
    }

    /// Consecutive days with at least one session, counting back from today
    /// (or yesterday, so an unread today doesn't instantly zero the streak).
    static func currentStreak(from sessions: [ReadingSession], calendar: Calendar) -> Int {
        guard !sessions.isEmpty else { return 0 }

        let days = Set(sessions.map { calendar.startOfDay(for: $0.startTime) })
        guard !days.isEmpty else { return 0 }

        let today = calendar.startOfDay(for: .now)
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else { return 0 }

        var cursor: Date
        if days.contains(today) {
            cursor = today
        } else if days.contains(yesterday) {
            cursor = yesterday
        } else {
            return 0
        }

        var streak = 0
        while days.contains(cursor) {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return streak
    }

    // MARK: Evaluation

    /// Syncs every Achievement row with current stats.
    /// Returns the ones that became unlocked during THIS call.
    @discardableResult
    static func evaluate(in context: ModelContext) -> [Achievement] {
        let stats = computeStats(in: context)
        let existing = (try? context.fetch(FetchDescriptor<Achievement>())) ?? []
        var byIdentifier = Dictionary(
            existing.map { ($0.identifier, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        var newlyUnlocked: [Achievement] = []

        for definition in definitions {
            let achievement: Achievement
            if let found = byIdentifier[definition.identifier] {
                achievement = found
            } else {
                achievement = Achievement(
                    identifier: definition.identifier,
                    title: definition.title,
                    detail: definition.detail,
                    symbolName: definition.symbolName,
                    progressCurrent: 0,
                    progressTarget: definition.target
                )
                context.insert(achievement)
                byIdentifier[definition.identifier] = achievement
            }

            // Only dirty the row when something actually changed. Blind
            // assignment marked all rows modified on every evaluate, forcing a
            // store write and invalidating every @Query observing achievements.
            if achievement.title != definition.title { achievement.title = definition.title }
            if achievement.detail != definition.detail { achievement.detail = definition.detail }
            if achievement.symbolName != definition.symbolName {
                achievement.symbolName = definition.symbolName
            }
            if achievement.progressTarget != definition.target {
                achievement.progressTarget = definition.target
            }

            let value = min(definition.progress(stats), definition.target)
            if achievement.progressCurrent != value {
                achievement.progressCurrent = value
            }

            if value >= definition.target, achievement.unlockedAt == nil {
                achievement.unlockedAt = .now
                newlyUnlocked.append(achievement)
            }
        }

        if context.hasChanges {
            context.saveChanges()
        }

        for achievement in newlyUnlocked {
            ActivityLog.record(
                .achievement,
                title: "Unlocked “\(achievement.title)”",
                detail: achievement.detail,
                in: context
            )
        }
        return newlyUnlocked
    }

    static func ordered(in context: ModelContext) -> [Achievement] {
        ordered((try? context.fetch(FetchDescriptor<Achievement>())) ?? [])
    }
}
