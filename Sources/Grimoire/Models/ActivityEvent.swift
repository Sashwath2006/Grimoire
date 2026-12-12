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

    var symbolName: String {
        switch self {
        case .session: return "book"
        case .finished: return "checkmark.seal.fill"
        case .bookmark: return "bookmark.fill"
        case .imported: return "square.and.arrow.down"
        case .normalized: return "wand.and.stars"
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
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: .now)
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
        try? context.save()
    }

    static func recent(limit: Int = 8, in context: ModelContext) -> [ActivityEvent] {
        var descriptor = FetchDescriptor<ActivityEvent>(
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        descriptor.fetchLimit = limit
        return (try? context.fetch(descriptor)) ?? []
    }

    private static func prune(in context: ModelContext) {
        let descriptor = FetchDescriptor<ActivityEvent>(
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        guard let all = try? context.fetch(descriptor), all.count > retentionLimit else { return }
        for stale in all[retentionLimit...] {
            context.delete(stale)
        }
    }
}
