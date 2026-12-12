//
//  Achievement.swift
//  Grimoire
//
//  Steam-style milestones. Rows are created on demand by AchievementEngine and
//  kept in sync with live library stats, so progress is always derived from
//  real sessions/bookmarks rather than incremented by hand.
//

import Foundation
import SwiftData

@Model
final class Achievement {

    /// Stable key matching an `AchievementDefinition`.
    @Attribute(.unique) var identifier: String

    var title: String
    var detail: String
    var symbolName: String

    /// Non-nil once earned.
    var unlockedAt: Date?

    var progressCurrent: Int
    var progressTarget: Int

    init(
        identifier: String,
        title: String,
        detail: String,
        symbolName: String,
        unlockedAt: Date? = nil,
        progressCurrent: Int = 0,
        progressTarget: Int = 1
    ) {
        self.identifier = identifier
        self.title = title
        self.detail = detail
        self.symbolName = symbolName
        self.unlockedAt = unlockedAt
        self.progressCurrent = progressCurrent
        self.progressTarget = max(1, progressTarget)
    }

    var isUnlocked: Bool { unlockedAt != nil }

    var fraction: Double {
        guard progressTarget > 0 else { return 0 }
        return min(1.0, Double(progressCurrent) / Double(progressTarget))
    }

    var progressLabel: String {
        isUnlocked ? "Unlocked" : "\(progressCurrent) / \(progressTarget)"
    }
}
