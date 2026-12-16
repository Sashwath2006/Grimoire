//
//  PDFKitRepresentable.swift
//  Grimoire
//
//  NSViewRepresentable bridge around PDFKit's PDFView plus the shared
//  ReaderController used by the toolbar and the inspector sidebar.
//

import SwiftUI
import AppKit
import PDFKit
import SwiftData
import Combine
import CoreImage
import QuartzCore

// MARK: - Reading Themes

enum ReaderTheme: String, CaseIterable, Identifiable, Sendable {
    case light
    case sepia
    case night

    var id: String { rawValue }

    var label: String {
        switch self {
        case .light: return "Light"
        case .sepia: return "Sepia"
        case .night: return "Night"
        }
    }

    var systemImage: String {
        switch self {
        case .light: return "sun.max"
        case .sepia: return "book.closed"
        case .night: return "moon.stars"
        }
    }

    /// Core Image layer filters applied to the PDFView's backing layer.
    var layerFilters: [CIFilter] {
        switch self {
        case .light:
            return []

        case .sepia:
            guard let sepia = CIFilter(name: "CISepiaTone") else { return [] }
            sepia.setValue(0.65, forKey: kCIInputIntensityKey)
            return [sepia]

        case .night:
            // Invert, then rotate hue by pi so photographs keep natural colours.
            var filters: [CIFilter] = []
            if let invert = CIFilter(name: "CIColorInvert") {
                filters.append(invert)
            }
            if let hue = CIFilter(name: "CIHueAdjust") {
                hue.setValue(Float.pi, forKey: kCIInputAngleKey)
                filters.append(hue)
            }
            return filters
        }
    }

    var canvasColor: NSColor {
        switch self {
        case .light: return NSColor.windowBackgroundColor
        case .sepia: return NSColor(calibratedRed: 0.93, green: 0.89, blue: 0.80, alpha: 1.0)
        case .night: return NSColor(calibratedWhite: 0.11, alpha: 1.0)
        }
    }
}

// MARK: - Outline

/// Flattened entry of a PDF's table of contents.
struct OutlineItem: Identifiable, Hashable {
    let id = UUID()
    let label: String
    let pageIndex: Int?
    let level: Int
}

// MARK: - Reader Controller

/// Shared state between `PDFKitRepresentable`, the reader toolbar and the inspector.
@MainActor
final class ReaderController: ObservableObject {

    @Published var currentPageIndex: Int = 0
    @Published var pageCount: Int = 0
    @Published var outline: [OutlineItem] = []
    @Published var theme: ReaderTheme = .light {
        didSet { applyTheme() }
    }

    @Published var paperPackage: PaperTexturePackage = .none {
        didSet { applyPaperOverlay() }
    }
    @Published var paperIntensity: Double = 0.5 {
        didSet { applyPaperOverlay() }
    }

    /// Set by the representable's coordinator.
    weak var pdfView: PDFView?
    private var paperLayer: CALayer?

    // MARK: Navigation

    func go(toPageIndex index: Int) {
        guard
            let pdfView,
            let document = pdfView.document,
            index >= 0, index < document.pageCount,
            let page = document.page(at: index)
        else { return }

        pdfView.go(to: page)
        currentPageIndex = index
    }

    // MARK: Theme

    func applyTheme() {
        guard let pdfView else { return }
        pdfView.wantsLayer = true
        pdfView.layer?.filters = theme.layerFilters
        pdfView.backgroundColor = theme.canvasColor
    }

    // MARK: Paper texture overlay

    /// Lays a procedural paper-grain texture over the page, blended so it
    /// never touches the actual rendered PDF pixels — purely a cosmetic
    /// sublayer, toggled and intensity-adjusted independently of the theme.
    func applyPaperOverlay() {
        guard let pdfView else { return }
        pdfView.wantsLayer = true
        guard let hostLayer = pdfView.layer else { return }

        let layer: CALayer
        if let existing = paperLayer {
            layer = existing
        } else {
            layer = CALayer()
            layer.zPosition = 1000
            hostLayer.addSublayer(layer)
            paperLayer = layer
        }

        guard paperPackage != .none, paperIntensity > 0 else {
            layer.isHidden = true
            layer.contents = nil
            return
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.frame = hostLayer.bounds
        layer.isHidden = false
        layer.compositingFilter = paperPackage.blendMode
        layer.opacity = Float(paperIntensity)
        if let texture = PaperTextureService.texture(for: paperPackage, size: hostLayer.bounds.size) {
            layer.contents = texture
            layer.contentsGravity = .resize
        }
        CATransaction.commit()
    }

    // MARK: Outline

    func loadOutline(from document: PDFDocument?) {
        guard let root = document?.outlineRoot else {
            outline = []
            return
        }

        var items: [OutlineItem] = []
        flatten(outline: root, level: -1, into: &items)
        self.outline = items
    }

    private func flatten(outline node: PDFOutline, level: Int, into items: inout [OutlineItem]) {
        // The root node itself is a container with no label.
        if level >= 0 {
            let label = (node.label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !label.isEmpty {
                var pageIndex: Int?
                if
                    let page = node.destination?.page,
                    let document = page.document
                {
                    pageIndex = document.index(for: page)
                }
                items.append(OutlineItem(label: label, pageIndex: pageIndex, level: level))
            }
        }

        for childIndex in 0..<node.numberOfChildren {
            if let child = node.child(at: childIndex) {
                flatten(outline: child, level: level + 1, into: &items)
            }
        }
    }
}

// MARK: - Representable

struct PDFKitRepresentable: NSViewRepresentable {

    let book: Book
    @ObservedObject var controller: ReaderController
    @ObservedObject var tracker: ReadingTracker
    let modelContext: ModelContext

    /// Called whenever the visible page changes (already debounced by PDFKit).
    var onPageChange: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            book: book,
            controller: controller,
            tracker: tracker,
            modelContext: modelContext,
            onPageChange: onPageChange
        )
    }

    func makeNSView(context: Context) -> PDFView {
        let pdfView = PDFView()

        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.displaysPageBreaks = true
        pdfView.wantsLayer = true

        if let document = PDFDocument(url: book.fileURL) {
            pdfView.document = document
            controller.pageCount = document.pageCount
            controller.loadOutline(from: document)

            // Restore the last read position (exact line if available).
            ReadingPositionService.restore(pdfView: pdfView, book: book, document: document)
            controller.currentPageIndex = min(max(0, book.lastReadPageIndex), max(0, document.pageCount - 1))
        }

        controller.pdfView = pdfView
        controller.applyTheme()
        controller.applyPaperOverlay()

        context.coordinator.observe(pdfView: pdfView)
        return pdfView
    }

    func updateNSView(_ pdfView: PDFView, context: Context) {
        context.coordinator.onPageChange = onPageChange

        // Keep the layer filters in sync if the theme changed from the toolbar.
        if pdfView.layer?.filters as? [CIFilter] == nil || controller.pdfView !== pdfView {
            controller.pdfView = pdfView
        }
        controller.applyTheme()
        controller.applyPaperOverlay()
    }

    static func dismantleNSView(_ pdfView: PDFView, coordinator: Coordinator) {
        coordinator.stopObserving()
    }

    // MARK: Coordinator

    @MainActor
    final class Coordinator: NSObject {

        private let book: Book
        private let controller: ReaderController
        private let tracker: ReadingTracker
        private let modelContext: ModelContext
        var onPageChange: (Int) -> Void

        private var observers: [NSObjectProtocol] = []
        private var activityMonitor: Any?
        private var captureTimer: Timer?
        private weak var pdfView: PDFView?

        init(
            book: Book,
            controller: ReaderController,
            tracker: ReadingTracker,
            modelContext: ModelContext,
            onPageChange: @escaping (Int) -> Void
        ) {
            self.book = book
            self.controller = controller
            self.tracker = tracker
            self.modelContext = modelContext
            self.onPageChange = onPageChange
            super.init()
        }

        func observe(pdfView: PDFView) {
            stopObserving()
            self.pdfView = pdfView

            let center = NotificationCenter.default

            let pageChanged = center.addObserver(
                forName: .PDFViewPageChanged,
                object: pdfView,
                queue: .main
            ) { [weak self, weak pdfView] _ in
                MainActor.assumeIsolated {
                    guard let pdfView else { return }
                    self?.handlePageChange(in: pdfView)
                    self?.schedulePositionCapture()
                }
            }
            observers.append(pageChanged)

            // Scope to THIS pdf view's scroll view. With object: nil this
            // fired for live scroll in every NSScrollView in the app.
            let scrolled = center.addObserver(
                forName: NSScrollView.didLiveScrollNotification,
                object: pdfView.enclosingScrollView,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.tracker.registerActivity()
                    self?.schedulePositionCapture()
                }
            }
            observers.append(scrolled)

            // Keep the paper-texture overlay's frame matched to the view
            // whenever the window/pane resizes — it isn't routed through
            // SwiftUI's updateNSView, since AppKit handles plain frame
            // changes itself.
            pdfView.postsFrameChangedNotifications = true
            let resized = center.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: pdfView,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.controller.applyPaperOverlay()
                }
            }
            observers.append(resized)

            // Local mouse / key activity keeps the session out of idle pause.
            // .mouseMoved fired 60-120x/sec for any pointer movement; scroll,
            // click and key events are sufficient for 60s idle detection.
            activityMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [.scrollWheel, .leftMouseDown, .keyDown]
            ) { [weak self] event in
                MainActor.assumeIsolated {
                    self?.tracker.registerActivity()
                }
                return event
            }
        }

        /// Debounced so a long scroll only captures once it actually settles,
        /// rather than on every intermediate frame.
        private func schedulePositionCapture() {
            captureTimer?.invalidate()
            captureTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let pdfView = self.pdfView else { return }
                    ReadingPositionService.captureAutomatic(pdfView: pdfView, book: self.book)
                    self.modelContext.saveChanges()
                }
            }
        }

        private func handlePageChange(in pdfView: PDFView) {
            guard
                let document = pdfView.document,
                let page = pdfView.currentPage
            else { return }

            let index = document.index(for: page)
            guard index != controller.currentPageIndex else { return }

            controller.currentPageIndex = index
            tracker.registerPageTurn()
            onPageChange(index)
        }

        func stopObserving() {
            for observer in observers {
                NotificationCenter.default.removeObserver(observer)
            }
            observers.removeAll()

            captureTimer?.invalidate()
            captureTimer = nil

            if let activityMonitor {
                NSEvent.removeMonitor(activityMonitor)
                self.activityMonitor = nil
            }
        }
    }
}
