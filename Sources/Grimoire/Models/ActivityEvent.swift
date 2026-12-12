//
//  ActivityEvent.swift
//  Grimoire
//
//  Append-only feed powering the Steam-style "Recent Activity" panel.
//  Denormalised on purpose: an event keeps its own title/thumbnail so the feed
//  still reads correctly after the book it refers to is deleted.
//

import Foundation
import SwiftData

enum ActivityKind: String, Codable, CaseIterable, Sendable {
    case session
    case finished
    case bookmark
    case imported
    case normalized
    case achievement

    var symbolName: String {
        switch self {
        case .session: return "book"
        case .finished: return "checkmark.seal.fill"
        case .bookmark: return "bookmark.fill"
        case .imported: return "square.and.arrow.down"
        case .normalized: return "wand.and.stars"
        case .achievement: return "trophy.fill"
        }
    }
}

@Model
final class ActivityEvent {

    @Attribute(.unique) var id: UUID

    var kindRaw: String
    var title: String
    var detail: String
    var date: Date

    var bookTitle: String?

    @Attribute(.externalStorage) var thumbnailData: Data?

    init(
        id: UUID = UUID(),
        kind: ActivityKind,
        title: String,
        detail: String = "",
        date: Date = .now,
        bookTitle: String? = nil,
        thumbnailData: Data? = nil
    ) {
        self.id = id
        self.kindRaw = kind.rawValue
        self.title = title
        self.detail = detail
        self.date = date
        self.bookTitle = bookTitle
        self.thumbnailData = thumbnailData
    }

    var kind: ActivityKind {
        ActivityKind(rawValue: kindRaw) ?? .session
    }

    var relativeDate: String {
        Format.relativeDate(date)
    }
}

// MARK: - Logging helpers

@MainActor
enum ActivityLog {

    /// Keeps the feed bounded; the panel only ever shows the newest handful.
    static let retentionLimit = 300

    static func record(
        _ kind: ActivityKind,
        title: String,
        detail: String = "",
        book: Book? = nil,
        in context: ModelContext
    ) {
        let event = ActivityEvent(
            kind: kind,
            title: title,
            detail: detail,
            bookTitle: book?.title,
            thumbnailData: book?.coverImageData
        )
        context.insert(event)
        prune(in: context)
        context.saveChanges()
    }

    private static func prune(in context: ModelContext) {
        // Fetch only the tail beyond the retention window — the old code
        // materialised every event (each carrying an external-storage cover
        // blob) just to test a count, on every single log write.
        var descriptor = FetchDescriptor<ActivityEvent>(
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        descriptor.fetchOffset = retentionLimit
        descriptor.fetchLimit = 200

        guard let stale = try? context.fetch(descriptor), !stale.isEmpty else { return }
        for event in stale {
            context.delete(event)
        }
    }
}
