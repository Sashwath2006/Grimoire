//
//  PDFImportService.swift
//  Grimoire
//
//  Copies imported PDFs into a managed Application Support directory so that
//  moving/renaming the original file in Finder never breaks the library link.
//  Supports single files, multi-file selection, and recursive folder import.
//

import Foundation
import PDFKit
import AppKit
import SwiftData
import CryptoKit
import UniformTypeIdentifiers

enum PDFImportError: LocalizedError {
    case notAPDF(URL)
    case unreadableDocument(URL)
    case storageUnavailable
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .notAPDF(let url):
            return "\"\(url.lastPathComponent)\" is not a PDF file."
        case .unreadableDocument(let url):
            return "Could not read \"\(url.lastPathComponent)\". The file may be corrupt or password protected."
        case .storageUnavailable:
            return "Grimoire could not access its Application Support directory."
        case .saveFailed:
            return "The library could not be saved. No books were added."
        }
    }
}

/// One PDF that was skipped because its bytes already exist in the library.
struct DuplicateEntry: Identifiable {
    let id = UUID()
    /// Filename of the file the user tried to import.
    let fileName: String
    /// Title of the book already in the library.
    let existingTitle: String
    /// True when the clash was against another file in the *same* selection.
    let withinSameBatch: Bool
}

/// Outcome of a batch / folder import.
struct ImportResult {
    var imported: [Book] = []
    var errors: [Error] = []
    /// PDFs skipped because identical content is already present.
    var duplicates: [DuplicateEntry] = []
    /// Total number of PDFs discovered, including duplicates and failures.
    var scanned: Int = 0

    var failureCount: Int { errors.count }
    var hasDuplicates: Bool { !duplicates.isEmpty }

    var summary: String {
        if scanned == 0 {
            return "No PDF files were found in the selection."
        }

        var parts: [String] = []
        parts.append("Imported \(imported.count) of \(scanned) PDF\(scanned == 1 ? "" : "s").")
        if !duplicates.isEmpty {
            parts.append("\(duplicates.count) skipped as duplicate\(duplicates.count == 1 ? "" : "s").")
        }
        if !errors.isEmpty {
            parts.append("\(errors.count) failed.")
        }
        return parts.joined(separator: " ")
    }

    /// Human-readable list for the duplicate alert.
    var duplicateDetail: String {
        duplicates.prefix(12).map { entry in
            entry.withinSameBatch
                ? "• \(entry.fileName) — another copy is already in this selection"
                : "• \(entry.fileName) — already in your library as “\(entry.existingTitle)”"
        }.joined(separator: "\n")
        + (duplicates.count > 12 ? "\n…and \(duplicates.count - 12) more." : "")
    }

    /// Human-readable list of failures. Previously only `errors.first` was
    /// ever shown, and only when the batch had no duplicates — so failures
    /// in a mixed batch were silently dropped.
    var errorDetail: String {
        guard !errors.isEmpty else { return "" }
        let lines = errors.prefix(10)
            .map { "• \($0.localizedDescription)" }
            .joined(separator: "\n")
        let more = errors.count > 10 ? "\n…and \(errors.count - 10) more." : ""
        return "\(Format.plural(errors.count, "file")) could not be imported:\n\n\(lines)\(more)"
    }
}

/// Stateless helper around PDF file storage, metadata extraction and cover rendering.
struct PDFImportService {

    // MARK: - Managed Storage

    static let storageFolderName = "Grimoire"
    /// Pre-rename folder; migrated on first launch so libraries survive.
    static let legacyStorageFolderName = "FolioReader"

    private static var applicationSupportBase: URL {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? URL(fileURLWithPath: NSTemporaryDirectory())
    }

    /// `~/Library/Application Support/Grimoire/Books/`
    static var booksDirectory: URL {
        let dir = applicationSupportBase
            .appendingPathComponent(storageFolderName, isDirectory: true)
            .appendingPathComponent("Books", isDirectory: true)

        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(
                at: dir,
                withIntermediateDirectories: true
            )
        }
        return dir
    }

    @discardableResult
    static func prepareStorage() -> Bool {
        migrateLegacyStorageIfNeeded()
        return FileManager.default.fileExists(atPath: booksDirectory.path)
    }

    /// Moves books from the old `FolioReader/Books` folder into `Grimoire/Books`.
    ///
    /// `Book.storedFileName` is a bare UUID filename resolved against
    /// `booksDirectory`, so relocating the files keeps every SwiftData record,
    /// bookmark, session and reading position intact. Idempotent: once the old
    /// folder is gone this does nothing.
    @discardableResult
    static func migrateLegacyStorageIfNeeded() -> Int {
        let fileManager = FileManager.default
        let base = applicationSupportBase

        let legacyRoot = base.appendingPathComponent(legacyStorageFolderName, isDirectory: true)
        let legacyBooks = legacyRoot.appendingPathComponent("Books", isDirectory: true)

        var isDirectory: ObjCBool = false
        guard
            fileManager.fileExists(atPath: legacyBooks.path, isDirectory: &isDirectory),
            isDirectory.boolValue
        else { return 0 }

        let destination = base
            .appendingPathComponent(storageFolderName, isDirectory: true)
            .appendingPathComponent("Books", isDirectory: true)

        try? fileManager.createDirectory(at: destination, withIntermediateDirectories: true)

        let contents = (try? fileManager.contentsOfDirectory(
            at: legacyBooks,
            includingPropertiesForKeys: nil
        )) ?? []

        var moved = 0
        for source in contents {
            let target = destination.appendingPathComponent(source.lastPathComponent)
            guard !fileManager.fileExists(atPath: target.path) else { continue }
            do {
                try fileManager.moveItem(at: source, to: target)
                moved += 1
            } catch {
                // Fall back to a copy; never lose the original on a failed move.
                try? fileManager.copyItem(at: source, to: target)
            }
        }

        // Clean up the old tree only once it is genuinely empty.
        let leftovers = (try? fileManager.contentsOfDirectory(atPath: legacyBooks.path))?.count ?? 1
        if leftovers == 0 {
            try? fileManager.removeItem(at: legacyBooks)
            let rootLeftovers = (try? fileManager.contentsOfDirectory(atPath: legacyRoot.path))?.count ?? 1
            if rootLeftovers == 0 {
                try? fileManager.removeItem(at: legacyRoot)
            }
        }
        return moved
    }

    // MARK: - Security Scoped Access

    /// Starts scoped access on each URL; returns only the ones that need releasing.
    static func beginScopedAccess(for urls: [URL]) -> [URL] {
        urls.filter { $0.startAccessingSecurityScopedResource() }
    }

    static func endScopedAccess(for urls: [URL]) {
        for url in urls {
            url.stopAccessingSecurityScopedResource()
        }
    }

    // MARK: - Folder Expansion

    /// Expands a mixed selection of files and folders into a flat, de-duplicated
    /// list of PDF URLs. Folders are walked recursively, skipping hidden files
    /// and the insides of packages (.app, .rtfd, …).
    static func collectPDFURLs(from urls: [URL]) -> [URL] {
        let fileManager = FileManager.default
        var result: [URL] = []
        var seenPaths = Set<String>()

        func appendIfNew(_ url: URL) {
            if seenPaths.insert(url.standardizedFileURL.path).inserted {
                result.append(url)
            }
        }

        for url in urls {
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
                continue
            }

            if isDirectory.boolValue {
                let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey]
                guard let enumerator = fileManager.enumerator(
                    at: url,
                    includingPropertiesForKeys: keys,
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]
                ) else { continue }

                for case let fileURL as URL in enumerator {
                    guard fileURL.pathExtension.lowercased() == "pdf" else { continue }
                    let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey])
                    guard values?.isRegularFile == true else { continue }
                    appendIfNew(fileURL)
                }

            } else if url.pathExtension.lowercased() == "pdf" {
                appendIfNew(url)
            }
        }

        return result.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
    }

    // MARK: - Content Identity

    /// SHA-256 of the file's bytes, streamed in 1 MB chunks so a 500 MB PDF
    /// never lands in memory. This is the duplicate-detection identity:
    /// filename-independent, so a renamed copy is still recognised.
    static func contentHash(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        var hasher = SHA256()
        while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Builds hash → title for everything already in the library, backfilling
    /// `contentHash` for books imported before duplicate detection existed.
    @MainActor
    static func existingHashes(in context: ModelContext) -> [String: String] {
        guard let books = try? context.fetch(FetchDescriptor<Book>()) else { return [:] }

        var map: [String: String] = [:]
        var didBackfill = false

        for book in books {
            if book.contentHash == nil {
                book.contentHash = contentHash(of: book.fileURL)
                didBackfill = true
            }
            if let hash = book.contentHash {
                map[hash] = book.title
            }
        }
        if didBackfill { context.saveChanges() }
        return map
    }

    // MARK: - Import

    /// Imports a single PDF: copies it into managed storage and builds a `Book`.
    /// The returned model is **not** inserted into a context.
    static func makeBook(from sourceURL: URL, precomputedHash: String? = nil) throws -> Book {
        guard sourceURL.pathExtension.lowercased() == "pdf" else {
            throw PDFImportError.notAPDF(sourceURL)
        }

        // Individually picked URLs need their own scope. Children of an
        // already-scoped folder simply return false here, which is harmless.
        let scoped = sourceURL.startAccessingSecurityScopedResource()
        defer { if scoped { sourceURL.stopAccessingSecurityScopedResource() } }

        guard let document = PDFDocument(url: sourceURL) else {
            throw PDFImportError.unreadableDocument(sourceURL)
        }

        let storedFileName = "\(UUID().uuidString).pdf"
        let destination = booksDirectory.appendingPathComponent(storedFileName)

        guard FileManager.default.fileExists(atPath: booksDirectory.path) else {
            throw PDFImportError.storageUnavailable
        }

        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: sourceURL, to: destination)

        let metadata = extractMetadata(from: document, fallbackURL: sourceURL)

        // Analyze the copy we just made, not the source — this is the file the
        // reader will actually render.
        let diagnosis = PDFDiagnosticsService.analyze(fileURL: destination)

        let book = Book(
            title: metadata.title,
            author: metadata.author,
            storedFileName: storedFileName,
            coverImageData: renderCover(from: document),
            totalPages: document.pageCount,
            lastReadPageIndex: 0,
            status: .upNext
        )
        book.diagnosis = diagnosis
        book.contentHash = precomputedHash ?? contentHash(of: destination)
        return book
    }

    /// Batch import of any mix of PDF files and folders.
    ///
    /// Yields between files so a large folder import keeps the UI responsive
    /// and can report live progress.
    @MainActor
    @discardableResult
    static func importPDFs(
        at urls: [URL],
        into context: ModelContext,
        allowDuplicates: Bool = false,
        onProgress: ((Int, Int) -> Void)? = nil
    ) async -> ImportResult {

        // Hold scope on the picked roots for the whole walk + copy.
        let scopedRoots = beginScopedAccess(for: urls)
        defer { endScopedAccess(for: scopedRoots) }

        let pdfURLs = collectPDFURLs(from: urls)
        var result = ImportResult(scanned: pdfURLs.count)

        onProgress?(0, pdfURLs.count)
        guard !pdfURLs.isEmpty else { return result }

        // hash → title of everything already stored (backfilled if needed).
        var seen: [String: String] = allowDuplicates ? [:] : existingHashes(in: context)
        // Hashes added during THIS batch, to catch the same file twice.
        var addedThisBatch = Set<String>()

        for (index, url) in pdfURLs.enumerated() {
            defer {
                onProgress?(index + 1, pdfURLs.count)
            }

            // Hash the SOURCE first: a duplicate then costs no copy, no parse
            // and no cover render.
            let hash = allowDuplicates ? nil : contentHash(of: url)

            if let hash, let existingTitle = seen[hash] {
                result.duplicates.append(
                    DuplicateEntry(
                        fileName: url.lastPathComponent,
                        existingTitle: existingTitle,
                        withinSameBatch: addedThisBatch.contains(hash)
                    )
                )
                await Task.yield()
                continue
            }

            do {
                let book = try makeBook(from: url, precomputedHash: hash)
                context.insert(book)
                result.imported.append(book)
                if let hash {
                    seen[hash] = book.title
                    addedThisBatch.insert(hash)
                }
            } catch {
                result.errors.append(error)
            }

            await Task.yield()
        }

        if !result.imported.isEmpty {
            // A failed batch save means nothing was persisted — report it
            // instead of claiming a successful import.
            if !context.saveChanges() {
                result.errors.append(PDFImportError.saveFailed)
                result.imported.removeAll()
            }
        }
        return result
    }

    // MARK: - Metadata

    struct Metadata {
        var title: String
        var author: String
    }

    static func extractMetadata(from document: PDFDocument, fallbackURL: URL) -> Metadata {
        let attributes = document.documentAttributes ?? [:]

        let rawTitle = attributes[PDFDocumentAttribute.titleAttribute] as? String
        let rawAuthor = attributes[PDFDocumentAttribute.authorAttribute] as? String

        let title = rawTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        let author = rawAuthor?.trimmingCharacters(in: .whitespacesAndNewlines)

        return Metadata(
            title: (title?.isEmpty == false)
                ? title!
                : fallbackURL.deletingPathExtension().lastPathComponent,
            author: (author?.isEmpty == false) ? author! : "Unknown Author"
        )
    }

    // MARK: - Cover Rendering

    /// Renders page 0 into a ~400pt wide JPEG.
    static func renderCover(from document: PDFDocument, targetWidth: CGFloat = 400) -> Data? {
        guard let page = document.page(at: 0) else { return nil }

        let pageBounds = page.bounds(for: .mediaBox)
        guard pageBounds.width > 0, pageBounds.height > 0 else { return nil }

        let scale = targetWidth / pageBounds.width
        let size = NSSize(
            width: targetWidth,
            height: max(1, (pageBounds.height * scale).rounded())
        )

        let image = page.thumbnail(of: size, for: .mediaBox)

        guard
            let tiff = image.tiffRepresentation,
            let rep = NSBitmapImageRep(data: tiff)
        else { return nil }

        return rep.representation(
            using: .jpeg,
            properties: [.compressionFactor: 0.8]
        )
    }

    // MARK: - Deletion

    /// Removes the managed copy of the PDF from disk.
    static func deleteStoredFile(for book: Book) {
        let url = booksDirectory.appendingPathComponent(book.storedFileName)
        try? FileManager.default.removeItem(at: url)
    }

    /// Deletes both the stored file and the SwiftData record.
    @MainActor
    static func delete(_ book: Book, from context: ModelContext) {
        deleteStoredFile(for: book)
        context.delete(book)
        context.saveChanges()
    }

}
