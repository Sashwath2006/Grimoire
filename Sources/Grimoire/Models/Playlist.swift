//
//  Playlist.swift
//  Grimoire
//

import Foundation
import SwiftData

@Model
final class Playlist {

    @Attribute(.unique) var id: UUID

    var name: String
    /// SF Symbol name used in the sidebar.
    var iconName: String
    var createdAt: Date

    /// Many-to-many; the inverse lives on `Book.playlists`.
    var books: [Book] = []

    init(
        id: UUID = UUID(),
        name: String,
        iconName: String = "books.vertical",
        createdAt: Date = .now,
        books: [Book] = []
    ) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.createdAt = createdAt
        self.books = books
    }

    /// SF Symbols offered when creating a playlist.
    static let availableIcons: [String] = [
        "books.vertical", "bookmark", "star", "heart", "flame",
        "leaf", "graduationcap", "briefcase", "moon.stars", "sparkles"
    ]
}
