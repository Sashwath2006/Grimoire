//
//  Book.swift
//  Grimoire
//
//  The central SwiftData model describing an imported PDF book.
//

import Foundation
import SwiftData

// MARK: - Reading Status

/// Lifecycle state of a book in the library.
enum ReadingStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case upNext
    case reading
    case finished

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .upNext: return "Up Next"
        case .reading: return "Currently Reading"
        case .finished: return "Finished"
        }
    }

    var systemImage: String {
        switch self {
        case .upNext: return "clock"
        case .reading: return "book"
        case .finished: return "checkmark.circle"
        }
    }
}

// MARK: - Book

@Model
final class Book {

    @Attribute(.unique) var id: UUID

    var title: String
    var author: String

    /// UUID-based file name inside `Application Support/Grimoire/Books/`.
    var storedFileName: String

    @Attribute(.externalStorage) var coverImageData: Data?

    var totalPages: Int
    var lastReadPageIndex: Int
    var lastScrollOffsetY: Double

    /// Persisted raw value backing the `status` helper.
    var statusRaw: String

    var dateAdded: Date
    var dateFinished: Date?

    // MARK: Health
    //
    // Both optional so SwiftData performs a lightweight migration for libraries
    // created before diagnostics existed.

    /// Raw form of `PDFDiagnosis`; nil means "not analyzed yet".
    var diagnosisRaw: String?

    /// Set when the stored file has been re-encoded by PDFNormalizationService.
    var normalizedAt: Date?

    /// SHA-256 of the PDF bytes — the identity used for duplicate detection.
    /// Optional so pre-existing libraries migrate and backfill lazily.
    var contentHash: String?

    // MARK: Relationships

    @Relationship(deleteRule: .cascade, inverse: \Bookmark.book)
    var bookmarks: [Bookmark] = []

    @Relationship(deleteRule: .cascade, inverse: \ReadingSession.book)
    var sessions: [ReadingSession] = []

    @Relationship(inverse: \Playlist.books)
    var playlists: [Playlist] = []

    // MARK: Init

    init(
        id: UUID = UUID(),
        title: String,
        author: String = "Unknown Author",
        storedFileName: String,
        coverImageData: Data? = nil,
        totalPages: Int = 0,
        lastReadPageIndex: Int = 0,
        lastScrollOffsetY: Double = 0,
        status: ReadingStatus = .upNext,
        dateAdded: Date = .now,
        dateFinished: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.storedFileName = storedFileName
        self.coverImageData = coverImageData
        self.totalPages = totalPages
        self.lastReadPageIndex = lastReadPageIndex
        self.lastScrollOffsetY = lastScrollOffsetY
        self.statusRaw = status.rawValue
        self.dateAdded = dateAdded
        self.dateFinished = dateFinished
    }

    // MARK: Computed Helpers

    /// Type-safe accessor over `statusRaw`. Keeps `dateFinished` consistent.
    var status: ReadingStatus {
        get { ReadingStatus(rawValue: statusRaw) ?? .upNext }
        set {
            statusRaw = newValue.rawValue
            switch newValue {
            case .finished:
                if dateFinished == nil { dateFinished = .now }
            case .reading, .upNext:
                dateFinished = nil
            }
        }
    }

    /// Reading progress in the range `0.0 ... 1.0`.
    var progressPercentage: Double {
        guard totalPages > 0 else { return 0 }
        let read = Double(lastReadPageIndex + 1)
        return min(1.0, max(0.0, read / Double(totalPages)))
    }

    /// Total time spent reading this book across every recorded session.
    var totalSecondsRead: TimeInterval {
        sessions.reduce(0) { $0 + $1.durationSeconds }
    }

    /// On-disk location of the copied PDF.
    var fileURL: URL {
        PDFImportService.booksDirectory.appendingPathComponent(storedFileName)
    }

    // MARK: Health helpers

    /// Structural diagnosis recorded at import; `nil` until analyzed.
    var diagnosis: PDFDiagnosis? {
        get { diagnosisRaw.flatMap(PDFDiagnosis.init(rawValue:)) }
        set { diagnosisRaw = newValue?.rawValue }
    }

    /// True when the file has a detected problem that has not been repaired.
    var needsAttention: Bool {
        guard let diagnosis else { return false }
        return diagnosis.isProblem && normalizedAt == nil
    }

    /// True when the detected problem is one normalization can actually fix.
    var canNormalize: Bool {
        guard let diagnosis else { return false }
        return diagnosis.isNormalizable && normalizedAt == nil
    }

    /// Case-insensitive title/author match used by both the shell's grid
    /// filter and the sidebar's group filter.
    func matches(query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return true }
        return title.localizedCaseInsensitiveContains(trimmed)
            || author.localizedCaseInsensitiveContains(trimmed)
    }

    /// Re-runs analysis against the file currently on disk.
    @discardableResult
    func refreshDiagnosis() -> PDFDiagnosis {
        let result = PDFDiagnosticsService.analyze(fileURL: fileURL)
        diagnosis = result
        return result
    }
}
