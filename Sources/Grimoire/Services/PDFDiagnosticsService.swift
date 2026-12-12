//
//  PDFDiagnosticsService.swift
//  Grimoire
//
//  Native (zero-dependency) structural analysis of a PDF, run at import time.
//
//  Detects the condition that makes CoreGraphics log
//  "failed to find Base14 character name `ff'." — a NON-EMBEDDED font whose
//  /Encoding /Differences array requests glyph names that do not exist in the
//  Base-14 standard font complement. Those glyphs render as blanks.
//
//  Derived empirically: a pdfTeX-produced file declaring /Times-Roman with no
//  FontFile and 243 custom Differences entries (including dotlessj/ff/ffi/ffl)
//  produced 13 CoreGraphics warnings; the same file re-encoded with
//  BaseEncoding=WinAnsiEncoding and only fi/fl/quoteright/quoteleft produced none.
//

import Foundation
import CoreGraphics
import PDFKit

// MARK: - Diagnosis

enum PDFDiagnosis: Equatable {
    /// Nothing detected; renders faithfully.
    case clean
    /// Password protected — cannot be read or normalized.
    case encrypted
    /// Structurally broken; PDFKit/CG could not open it.
    case unreadable
    /// Non-embedded fonts requesting glyphs the Base-14 set cannot supply.
    case substitutedGlyphs(fonts: [String], glyphs: [String])

    var isProblem: Bool { self != .clean }

    /// Only glyph substitution is repairable by re-encoding.
    var isNormalizable: Bool {
        if case .substitutedGlyphs = self { return true }
        return false
    }

    var shortLabel: String {
        switch self {
        case .clean: return "OK"
        case .encrypted: return "Locked"
        case .unreadable: return "Damaged"
        case .substitutedGlyphs: return "Font issue"
        }
    }

    var systemImage: String {
        switch self {
        case .clean: return "checkmark.seal"
        case .encrypted: return "lock"
        case .unreadable: return "exclamationmark.triangle"
        case .substitutedGlyphs: return "textformat.abc.dottedunderline"
        }
    }

    var explanation: String {
        switch self {
        case .clean:
            return "No rendering problems detected."
        case .encrypted:
            return "This PDF is password protected and cannot be opened."
        case .unreadable:
            return "This PDF is damaged and could not be parsed."
        case .substitutedGlyphs(let fonts, let glyphs):
            let f = fonts.prefix(3).joined(separator: ", ")
            let g = glyphs.prefix(6).joined(separator: ", ")
            return """
            Fonts are not embedded (\(f)) and request glyphs the system \
            substitute cannot supply (\(g)). Those characters may render as blanks. \
            Normalizing re-encodes the file to standard glyph names.
            """
        }
    }

    // MARK: Persistence

    /// Compact string form stored on `Book.diagnosisRaw`.
    var rawValue: String {
        switch self {
        case .clean: return "clean"
        case .encrypted: return "encrypted"
        case .unreadable: return "unreadable"
        case .substitutedGlyphs(let fonts, let glyphs):
            return "glyphs|\(fonts.joined(separator: ","))|\(glyphs.joined(separator: ","))"
        }
    }

    init?(rawValue: String) {
        switch rawValue {
        case "clean": self = .clean
        case "encrypted": self = .encrypted
        case "unreadable": self = .unreadable
        default:
            let parts = rawValue.components(separatedBy: "|")
            guard parts.count == 3, parts[0] == "glyphs" else { return nil }
            self = .substitutedGlyphs(
                fonts: parts[1].components(separatedBy: ",").filter { !$0.isEmpty },
                glyphs: parts[2].components(separatedBy: ",").filter { !$0.isEmpty }
            )
        }
    }
}

// MARK: - Service

struct PDFDiagnosticsService {

    /// Glyph names commonly emitted by TeX/older generators that the Base-14
    /// standard fonts do NOT provide. `fi` and `fl` are deliberately absent —
    /// they exist in the standard complement and render correctly.
    static let glyphsMissingFromBase14: Set<String> = [
        "ff", "ffi", "ffl", "ffj", "dotlessj", "dotlessJ",
        "longs", "IJ", "ij", "napostrophe", "germandbls.alt"
    ]

    /// Pages inspected. Font resources repeat heavily, so a small window is
    /// representative and keeps import fast.
    static let pageSampleLimit = 8

    // MARK: Entry point

    static func analyze(fileURL: URL) -> PDFDiagnosis {
        guard let pdfDoc = PDFDocument(url: fileURL) else { return .unreadable }
        if pdfDoc.isLocked || pdfDoc.isEncrypted { return .encrypted }
        guard pdfDoc.pageCount > 0 else { return .unreadable }

        guard let doc = CGPDFDocument(fileURL as CFURL) else { return .unreadable }

        var offendingFonts: [String] = []
        var offendingGlyphs: [String] = []

        let upper = min(doc.numberOfPages, pageSampleLimit)
        guard upper >= 1 else { return .unreadable }

        for pageNumber in 1...upper {
            guard
                let page = doc.page(at: pageNumber),
                let pageDict = page.dictionary
            else { continue }

            var resources: CGPDFDictionaryRef?
            guard
                CGPDFDictionaryGetDictionary(pageDict, "Resources", &resources),
                let resources
            else { continue }

            var fontDict: CGPDFDictionaryRef?
            guard
                CGPDFDictionaryGetDictionary(resources, "Font", &fontDict),
                let fontDict
            else { continue }

            // Collect keys first: mutating captured state inside the applier
            // block while also re-entering CGPDF lookups is crash-prone.
            var keys: [String] = []
            CGPDFDictionaryApplyBlock(fontDict, { key, _, _ in
                keys.append(String(cString: key))
                return true
            }, nil)

            for key in keys {
                var font: CGPDFDictionaryRef?
                guard
                    CGPDFDictionaryGetDictionary(fontDict, key, &font),
                    let font
                else { continue }

                guard !isEmbedded(font) else { continue }

                let missing = customGlyphNames(in: font)
                    .filter { glyphsMissingFromBase14.contains($0) }
                guard !missing.isEmpty else { continue }

                let name = baseFontName(of: font) ?? key
                if !offendingFonts.contains(name) { offendingFonts.append(name) }
                for glyph in missing where !offendingGlyphs.contains(glyph) {
                    offendingGlyphs.append(glyph)
                }
            }
        }

        guard !offendingFonts.isEmpty else { return .clean }
        return .substitutedGlyphs(
            fonts: offendingFonts.sorted(),
            glyphs: offendingGlyphs.sorted()
        )
    }

    // MARK: Font inspection

    private static func isEmbedded(_ font: CGPDFDictionaryRef) -> Bool {
        var descriptor: CGPDFDictionaryRef?
        guard
            CGPDFDictionaryGetDictionary(font, "FontDescriptor", &descriptor),
            let descriptor
        else { return false }

        for key in ["FontFile", "FontFile2", "FontFile3"] {
            var stream: CGPDFStreamRef?
            if CGPDFDictionaryGetStream(descriptor, key, &stream) { return true }
        }
        return false
    }

    private static func baseFontName(of font: CGPDFDictionaryRef) -> String? {
        var ref: UnsafePointer<Int8>?
        guard CGPDFDictionaryGetName(font, "BaseFont", &ref), let ref else { return nil }
        let raw = String(cString: ref)
        // Strip subset prefixes like "ZEBBZM+NimbusRomNo9L".
        if raw.count > 7, raw.dropFirst(6).first == "+" {
            return String(raw.dropFirst(7))
        }
        return raw
    }

    private static func customGlyphNames(in font: CGPDFDictionaryRef) -> [String] {
        var encoding: CGPDFDictionaryRef?
        guard
            CGPDFDictionaryGetDictionary(font, "Encoding", &encoding),
            let encoding
        else { return [] }

        var differences: CGPDFArrayRef?
        guard
            CGPDFDictionaryGetArray(encoding, "Differences", &differences),
            let differences
        else { return [] }

        var names: [String] = []
        for index in 0..<CGPDFArrayGetCount(differences) {
            var ref: UnsafePointer<Int8>?
            if CGPDFArrayGetName(differences, index, &ref), let ref {
                names.append(String(cString: ref))
            }
        }
        return names
    }
}
