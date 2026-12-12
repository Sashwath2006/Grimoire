//
//  PDFNormalizationService.swift
//  Grimoire
//
//  OPTIONAL repair step. The app is fully functional without it.
//
//  Re-encodes a PDF so non-embedded fonts use standard glyph names, which
//  removes CoreGraphics glyph-substitution warnings and blank glyphs. There is
//  no native API that rewrites font encodings without rasterizing (which would
//  destroy text selection and search), so this shells out to Ghostscript when
//  the user happens to have it installed. Absent gs, the app simply reports the
//  diagnosis and changes nothing.
//
//  NOTE: Process/exec is unavailable to a sandboxed app. If Grimoire is ever
//  sandboxed for distribution, `isAvailable` returns false and the feature
//  disables itself cleanly — no code changes required.
//

import Foundation
import PDFKit

enum NormalizationError: LocalizedError {
    case toolUnavailable
    case toolFailed(status: Int32, message: String)
    case outputUnreadable
    case pageCountChanged(before: Int, after: Int)

    var errorDescription: String? {
        switch self {
        case .toolUnavailable:
            return "Ghostscript was not found. Install it with `brew install ghostscript` to enable PDF normalization."
        case .toolFailed(let status, let message):
            return "Normalization failed (exit \(status)). \(message)"
        case .outputUnreadable:
            return "The normalized file could not be opened; the original was kept."
        case .pageCountChanged(let before, let after):
            return "Normalization changed the page count (\(before) → \(after)); the original was kept."
        }
    }
}

struct PDFNormalizationService {

    // MARK: - Tool discovery

    private static let candidatePaths = [
        "/opt/homebrew/bin/gs",
        "/usr/local/bin/gs",
        "/opt/local/bin/gs",
        "/usr/bin/gs"
    ]

    /// Located once per launch; cheap enough to recompute if nil.
    static var toolURL: URL? {
        for path in candidatePaths where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    static var isAvailable: Bool { toolURL != nil }

    static var unavailableReason: String {
        "Install Ghostscript (`brew install ghostscript`) to enable normalization."
    }

    // MARK: - Normalize

    /// Rewrites the book's stored file in place, **preserving the UUID filename**
    /// so bookmarks, sessions, playlists and reading progress all survive.
    ///
    /// The original is only replaced after the rewritten file is verified to
    /// open and to contain the same number of pages.
    @discardableResult
    static func normalize(fileURL: URL) throws -> (before: PDFDiagnosis, after: PDFDiagnosis) {
        guard let tool = toolURL else { throw NormalizationError.toolUnavailable }

        let before = PDFDiagnosticsService.analyze(fileURL: fileURL)

        guard let original = PDFDocument(url: fileURL) else {
            throw NormalizationError.outputUnreadable
        }
        let originalPageCount = original.pageCount

        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("folio-normalize-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: scratch) }

        let process = Process()
        process.executableURL = tool
        process.arguments = [
            "-o", scratch.path,
            "-sDEVICE=pdfwrite",
            "-dEmbedAllFonts=true",
            "-dSubsetFonts=true",
            "-dCompatibilityLevel=1.7",
            "-dPDFSETTINGS=/prepress",
            "-dNOPAUSE", "-dBATCH", "-dQUIET",
            fileURL.path
        ]

        let errorPipe = Pipe()
        process.standardError = errorPipe
        process.standardOutput = Pipe()

        try process.run()
        let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let message = String(data: errorData, encoding: .utf8) ?? ""
            throw NormalizationError.toolFailed(
                status: process.terminationStatus,
                message: String(message.prefix(300))
            )
        }

        // Verify before swapping anything.
        guard let rewritten = PDFDocument(url: scratch), rewritten.pageCount > 0 else {
            throw NormalizationError.outputUnreadable
        }
        guard rewritten.pageCount == originalPageCount else {
            throw NormalizationError.pageCountChanged(
                before: originalPageCount,
                after: rewritten.pageCount
            )
        }

        // Atomic-ish swap: keep a backup until the replace succeeds.
        let backup = scratch.deletingLastPathComponent()
            .appendingPathComponent("folio-backup-\(UUID().uuidString).pdf")
        try? FileManager.default.removeItem(at: backup)
        try FileManager.default.copyItem(at: fileURL, to: backup)

        do {
            try FileManager.default.removeItem(at: fileURL)
            try FileManager.default.copyItem(at: scratch, to: fileURL)
        } catch {
            // Roll back.
            try? FileManager.default.copyItem(at: backup, to: fileURL)
            try? FileManager.default.removeItem(at: backup)
            throw error
        }
        try? FileManager.default.removeItem(at: backup)

        let after = PDFDiagnosticsService.analyze(fileURL: fileURL)
        return (before, after)
    }
}
