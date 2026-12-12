//
//  Bookmark.swift
//  Grimoire
//

import Foundation
import SwiftData

@Model
final class Bookmark {

    @Attribute(.unique) var id: UUID

    var pageIndex: Int
    var title: String
    var note: String?
    var createdAt: Date

    var book: Book?

    init(
        id: UUID = UUID(),
        pageIndex: Int,
        title: String,
        note: String? = nil,
        createdAt: Date = .now,
        book: Book? = nil
    ) {
        self.id = id
        self.pageIndex = pageIndex
        self.title = title
        self.note = note
        self.createdAt = createdAt
        self.book = book
    }

    /// Human readable page label (1-based).
    var pageLabel: String { "Page \(pageIndex + 1)" }
}
