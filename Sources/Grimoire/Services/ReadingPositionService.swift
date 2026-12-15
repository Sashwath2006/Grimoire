//
//  ReadingPositionService.swift
//  Grimoire
//
//  Captures and restores a precise in-page reading position — not just
//  "page 42" but "the third line on page 42" — so closing and reopening a
//  book resumes exactly where the reader stopped.
//
//  A manually marked line (⌘L) additionally gets a persistent highlight
//  annotation, so it stays visible as a literal marker on the page — not
//  just a jump-to-position. The annotation lives only in the in-memory
//  PDFDocument for this session; it is never written back to the file.
//
//  PDFs are fixed-layout, so a normalized Y offset within a page stays
//  accurate for the life of the file. The one thing that can move it is
//  PDFNormalizationService re-encoding the file; Book.hasValidFinePosition
//  guards against trusting a stale offset in that case.
//

import Foundation
import PDFKit
import AppKit

enum ReadingPositionService {

    // MARK: - Locating the top visible line

    /// The line nearest the top of `pdfView`'s current viewport, with its
    /// page, a normalized Y offset (0 = top of page, 1 = bottom), its bounds
    /// (for the highlight annotation) and a text snippet for display. `nil`
    /// if the view has no page visible yet, or the page has no extractable
    /// text (e.g. an un-OCR'd scan).
    private static func topVisibleLine(
        in pdfView: PDFView
    ) -> (page: PDFPage, normalizedY: Double, bounds: CGRect?, snippet: String?)? {
        // A point just inside the top edge of the viewport, in the PDFView's
        // own (possibly flipped) bounds space — works regardless of which
        // coordinate convention this PDFKit build uses.
        let topY = pdfView.isFlipped ? pdfView.bounds.minY + 2 : pdfView.bounds.maxY - 2
        let viewportTop = NSPoint(x: pdfView.bounds.midX, y: topY)

        guard let page = pdfView.page(for: viewportTop, nearest: true) else { return nil }
        let pointOnPage = pdfView.convert(viewportTop, to: page)

        let pageBounds = page.bounds(for: .mediaBox)
        guard pageBounds.height > 0 else { return nil }

        // PDF page space has its origin at the bottom-left, Y increasing
        // upward — so a point near `pageBounds.maxY` is near the top of the page.
        let normalizedY = 1.0 - Double((pointOnPage.y - pageBounds.minY) / pageBounds.height)

        let lineSelection = page.selectionForLine(at: pointOnPage)
        let snippet = lineSelection?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
        let lineBounds = lineSelection.map { $0.bounds(for: page) }

        return (page, min(1, max(0, normalizedY)), lineBounds, snippet?.isEmpty == false ? snippet : nil)
    }

    // MARK: - Capture

    /// Called on a debounced timer after scrolling/page-turning settles.
    /// Silently does nothing if the view has no page visible (e.g. mid-layout).
    static func captureAutomatic(pdfView: PDFView, book: Book) {
        guard
            let document = pdfView.document,
            let found = topVisibleLine(in: pdfView)
        else { return }

        // A manual pin is a deliberate choice — don't let passive scrolling
        // silently overwrite it. (The reader can always pin again, or keep
        // reading forward, which will naturally take over once they do.)
        if book.lastReadIsManual, book.hasValidFinePosition { return }

        book.capturePosition(
            pageIndex: document.index(for: found.page),
            normalizedY: found.normalizedY,
            snippet: found.snippet,
            isManual: false
        )
    }

    /// Called from the explicit "Mark as last line read" action (⌘L).
    /// Prefers the reader's actual text selection if there is one; falls
    /// back to the topmost visible line otherwise, so the shortcut still
    /// does something sensible with no selection made. Also drops a
    /// persistent highlight on the marked line.
    @discardableResult
    static func captureManual(pdfView: PDFView, book: Book) -> Bool {
        guard let document = pdfView.document else { return false }

        if
            let selection = pdfView.currentSelection,
            let page = selection.pages.first
        {
            let bounds = selection.bounds(for: page)
            let pageBounds = page.bounds(for: .mediaBox)
            guard pageBounds.height > 0 else { return false }
            let normalizedY = 1.0 - Double((bounds.maxY - pageBounds.minY) / pageBounds.height)
            let snippet = selection.string?.trimmingCharacters(in: .whitespacesAndNewlines)

            book.capturePosition(
                pageIndex: document.index(for: page),
                normalizedY: min(1, max(0, normalizedY)),
                snippet: snippet?.isEmpty == false ? snippet : nil,
                isManual: true
            )
            markLine(bounds: bounds, on: page, in: document)
            return true
        }

        guard let found = topVisibleLine(in: pdfView) else { return false }
        book.capturePosition(
            pageIndex: document.index(for: found.page),
            normalizedY: found.normalizedY,
            snippet: found.snippet,
            isManual: true
        )
        if let bounds = found.bounds {
            markLine(bounds: bounds, on: found.page, in: document)
        }
        return true
    }

    // MARK: - Restore

    /// Navigates `pdfView` to the book's stored position: the exact line if
    /// `hasValidFinePosition`, otherwise just the top of the stored page.
    /// Re-applies the persistent highlight if the position was manually marked.
    static func restore(pdfView: PDFView, book: Book, document: PDFDocument) {
        let target = min(max(0, book.lastReadPageIndex), max(0, document.pageCount - 1))
        guard let page = document.page(at: target) else { return }

        guard book.hasValidFinePosition else {
            pdfView.go(to: page)
            return
        }

        let bounds = page.bounds(for: .mediaBox)
        let y = bounds.maxY - CGFloat(book.lastScrollOffsetY) * bounds.height
        let destination = PDFDestination(page: page, at: CGPoint(x: bounds.minX, y: y))
        pdfView.go(to: destination)

        guard book.lastReadIsManual, let snippet = book.lastReadSnippet else { return }
        // The highlight annotation isn't persisted to disk, so a freshly
        // loaded document needs it re-created from the stored snippet text.
        if let lineBounds = locate(snippet: snippet, on: page) {
            markLine(bounds: lineBounds, on: page, in: document)
        }
    }

    // MARK: - Highlight annotation

    /// Tags our injected annotation so it can be found and removed again
    /// without touching any genuine annotations already in the PDF.
    private static let markerTag = "grimoire.last-line-marker"

    /// Re-finds a previously marked line by its stored text, for annotation
    /// placement after a fresh document load.
    private static func locate(snippet: String, on page: PDFPage) -> CGRect? {
        guard
            let pageText = page.string,
            let found = pageText.range(of: snippet)
        else { return nil }
        let nsRange = NSRange(found, in: pageText)
        return page.selection(for: nsRange)?.bounds(for: page)
    }

    /// Removes any previous marker in the whole document (there's only ever
    /// one "last line read" at a time) and adds a highlight at `bounds`.
    private static func markLine(bounds: CGRect, on page: PDFPage, in document: PDFDocument) {
        for index in 0..<document.pageCount {
            guard let candidate = document.page(at: index) else { continue }
            for annotation in candidate.annotations where annotation.contents == markerTag {
                candidate.removeAnnotation(annotation)
            }
        }

        let annotation = PDFAnnotation(bounds: bounds.insetBy(dx: -1, dy: -1), forType: .highlight, withProperties: nil)
        annotation.color = NSColor.systemYellow.withAlphaComponent(0.45)
        annotation.contents = markerTag
        page.addAnnotation(annotation)
    }
}
