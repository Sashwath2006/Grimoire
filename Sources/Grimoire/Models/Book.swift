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

    /// Normalized Y offset (0 = top of page, 1 = bottom) within
    /// `lastReadPageIndex` for the "last line read" feature. Meaningless on
    /// its own — always check `hasValidFinePosition` before trusting it.
    var lastScrollOffsetY: Double

    /// Short text of the marked/auto-tracked line, shown in the library UI
    /// ("Continue reading: '…'"). `nil` means only page-level position exists
    /// (e.g. a scanned page with no extractable text).
    var lastReadSnippet: String?

    /// `true` if the position was explicitly pinned by the reader (⌘L)
    /// rather than inferred from scrolling.
    var lastReadIsManual: Bool = false

    /// Snapshot of `normalizedAt` taken when the fine position was captured.
    /// If the book is re-normalized afterwards, this stops matching
    /// `normalizedAt` and the fine offset is treated as stale (page-level
    /// position is still trusted — only the in-page offset is suspect).
    var lastReadPositionNormalizedAt: Date?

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
    ///
    /// A finished book always reports 100% regardless of the stored page
    /// index. This keeps completion state and reading position independent —
    /// previously "mark as finished" faked `lastReadPageIndex` to fill the
    /// bar, which destroyed the real position and made un-finishing impossible.
    var progressPercentage: Double {
        if status == .finished { return 1.0 }
        guard totalPages > 0 else { return 0 }
        let read = Double(lastReadPageIndex + 1)
        return min(1.0, max(0.0, read / Double(totalPages)))
    }

    // MARK: Status transitions
    //
    // The only supported way to change status. Callers must not poke
    // `status` and `lastReadPageIndex` independently.

    /// Marks the book complete **without touching reading position**.
    /// Returns `true` only if this call actually transitioned it, so callers
    /// don't log duplicate activity or re-evaluate achievements needlessly.
    @discardableResult
    func markFinished() -> Bool {
        guard status != .finished else { return false }
        status = .finished
        return true
    }

    /// Resumes a queued or finished book, keeping the reader's position.
    @discardableResult
    func resume() -> Bool {
        guard status != .reading else { return false }
        status = .reading
        return true
    }

    /// Returns the book to the queue and rewinds to the beginning —
    /// this is the "I want to read it again from the start" action.
    @discardableResult
    func resetToUpNext() -> Bool {
        guard status != .upNext || lastReadPageIndex != 0 else { return false }
        status = .upNext
        lastReadPageIndex = 0
        lastScrollOffsetY = 0
        lastReadSnippet = nil
        lastReadIsManual = false
        lastReadPositionNormalizedAt = nil
        return true
    }

    /// Applies a status change requested from the UI, routing to the correct
    /// transition so position handling stays in one place.
    @discardableResult
    func apply(_ newStatus: ReadingStatus) -> Bool {
        switch newStatus {
        case .finished: return markFinished()
        case .reading: return resume()
        case .upNext: return resetToUpNext()
        }
    }

    /// Advances state from a genuine page turn in the reader.
    /// Returns `true` if this turn finished the book for the first time.
    @discardableResult
    func recordPageTurn(to index: Int, pageCount: Int) -> Bool {
        lastReadPageIndex = index
        guard pageCount > 0 else { return false }
        totalPages = max(totalPages, pageCount)

        if index >= totalPages - 1 {
            return markFinished()
        }
        if status == .upNext {
            status = .reading
        }
        return false
    }

    // MARK: Fine reading position ("last line read")

    /// `true` when `lastScrollOffsetY` can be trusted to resume at the exact
    /// line, rather than just the page. Goes stale if the PDF was
    /// re-normalized after the position was captured.
    var hasValidFinePosition: Bool {
        lastReadPositionNormalizedAt == normalizedAt
    }

    /// Records a precise in-page reading position. `isManual` marks it as
    /// explicitly pinned (⌘L) rather than inferred from scroll settling —
    /// a manual pin always wins over a later automatic one at the same spot.
    func capturePosition(pageIndex: Int, normalizedY: Double, snippet: String?, isManual: Bool) {
        lastReadPageIndex = pageIndex
        lastScrollOffsetY = min(1, max(0, normalizedY))
        lastReadSnippet = snippet
        lastReadIsManual = isManual
        lastReadPositionNormalizedAt = normalizedAt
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
