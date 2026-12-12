//
//  ReadingGoal.swift
//  Grimoire
//

import Foundation
import SwiftData

@Model
final class ReadingGoal {

    /// One goal per calendar year.
    @Attribute(.unique) var year: Int

    var targetBooksCount: Int
    var dailyMinutesTarget: Int

    init(
        year: Int = Calendar.current.component(.year, from: .now),
        targetBooksCount: Int = 12,
        dailyMinutesTarget: Int = 30
    ) {
        self.year = year
        self.targetBooksCount = targetBooksCount
        self.dailyMinutesTarget = dailyMinutesTarget
    }
}
