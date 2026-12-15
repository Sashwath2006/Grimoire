//
//  ReaderContainerView.swift
//  Grimoire
//
//  Hosts the PDF canvas, the reader toolbar and the optional inspector sidebar.
//

import SwiftUI
import SwiftData
import PDFKit
import AppKit

struct ReaderContainerView: View {

    @Bindable var book: Book
    var onClose: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var controller = ReaderController()
    @StateObject private var tracker = ReadingTracker()

    @State private var showInspector = true
    @AppStorage("readerTheme") private var storedTheme: String = ReaderTheme.light.rawValue

    var body: some View {
        HStack(spacing: 0) {
            PDFKitRepresentable(
                book: book,
                controller: controller,
                tracker: tracker,
                modelContext: modelContext,
                onPageChange: handlePageChange
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if showInspector {
                Divider()
                InspectorSidebar(book: book, controller: controller)
                    .transition(.move(edge: .trailing))
            }
        }
        .navigationTitle(book.title)
        .navigationSubtitle(pageLabel)
        .toolbar { toolbarContent }
        .onAppear {
            controller.theme = ReaderTheme(rawValue: storedTheme) ?? .light
            if book.status != .finished { book.resume() }
            tracker.start(book: book)
        }
        .onDisappear(perform: finishSession)
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase != .active {
                tracker.stopAndSave(context: modelContext)
            }
        }
        .onChange(of: controller.theme) { _, newTheme in
            storedTheme = newTheme.rawValue
        }
        .animation(.easeInOut(duration: 0.18), value: showInspector)
    }

    // MARK: - Labels

    private var pageLabel: String {
        let total = max(book.totalPages, controller.pageCount)
        guard total > 0 else { return "" }
        return "Page \(controller.currentPageIndex + 1) of \(total)"
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {

        ToolbarItem(placement: .navigation) {
            Button {
                finishSession()
                onClose()
            } label: {
                Label("Library", systemImage: "chevron.left")
            }
            .help("Back to Library")
            .keyboardShortcut("[", modifiers: .command)
        }

        ToolbarItem(placement: .primaryAction) {
            Button(action: addBookmark) {
                Label("Bookmark", systemImage: isCurrentPageBookmarked ? "bookmark.fill" : "bookmark")
            }
            .help("Bookmark this page (⌘D)")
            .keyboardShortcut("d", modifiers: .command)
        }

        ToolbarItem(placement: .primaryAction) {
            Button(action: markLastLineRead) {
                Label("Mark as Last Line Read", systemImage: "text.line.first.and.arrowtriangle.forward")
            }
            .help("Pin your place at the selected line, or the top visible line if nothing is selected (⌘L)")
            .keyboardShortcut("l", modifiers: .command)
        }

        ToolbarItem(placement: .primaryAction) {
            Picker("Theme", selection: $controller.theme) {
                ForEach(ReaderTheme.allCases) { theme in
                    Label(theme.label, systemImage: theme.systemImage).tag(theme)
                }
            }
            .pickerStyle(.menu)
            .help("Reading theme")
        }

        ToolbarItem(placement: .primaryAction) {
            timerPill
        }

        ToolbarItem(placement: .primaryAction) {
            Button {
                showInspector.toggle()
            } label: {
                Label("Inspector", systemImage: "sidebar.right")
            }
            .help("Toggle inspector")
            .keyboardShortcut("i", modifiers: [.command, .option])
        }
    }

    private var timerPill: some View {
        HStack(spacing: 5) {
            Image(systemName: tracker.isPausedForIdle ? "pause.circle.fill" : "timer")
                .foregroundStyle(tracker.isPausedForIdle ? .orange : .green)
            Text(tracker.formattedElapsed)
                .font(.callout.monospacedDigit())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(Capsule().fill(.quaternary))
        .help(tracker.isPausedForIdle ? "Paused — idle or app inactive" : "Active reading time")
    }

    // MARK: - Actions

    private var isCurrentPageBookmarked: Bool {
        book.bookmarks.contains { $0.pageIndex == controller.currentPageIndex }
    }

    private func markLastLineRead() {
        guard let pdfView = controller.pdfView else { return }
        guard ReadingPositionService.captureManual(pdfView: pdfView, book: book) else { return }
        modelContext.saveChanges()
        tracker.registerActivity()
    }

    private func addBookmark() {
        let index = controller.currentPageIndex
        guard !isCurrentPageBookmarked else { return }

        let bookmark = Bookmark(
            pageIndex: index,
            title: outlineTitle(for: index) ?? "Page \(index + 1)",
            book: book
        )
        modelContext.insert(bookmark)
        modelContext.saveChanges()
        tracker.registerActivity()

        ActivityLog.record(
            .bookmark,
            title: "Bookmarked “\(bookmark.title)”",
            detail: "page \(index + 1)",
            book: book,
            in: modelContext
        )
        AchievementEngine.evaluate(in: modelContext)
    }

    /// Nearest preceding outline entry — gives bookmarks a meaningful name.
    private func outlineTitle(for pageIndex: Int) -> String? {
        controller.outline
            .filter { ($0.pageIndex ?? Int.max) <= pageIndex }
            .last?
            .label
    }

    private func handlePageChange(_ index: Int) {
        let total = max(book.totalPages, controller.pageCount)
        let justFinished = book.recordPageTurn(to: index, pageCount: total)

        if justFinished {
            ActivityLog.record(
                .finished,
                title: "Finished “\(book.title)”",
                detail: "\(book.totalPages) pages",
                book: book,
                in: modelContext
            )
            AchievementEngine.evaluate(in: modelContext)
        }
        modelContext.saveChanges()
    }

    private func finishSession() {
        if let session = tracker.stopAndSave(context: modelContext) {
            let minutes = Int(session.durationSeconds / 60)
            ActivityLog.record(
                .session,
                title: "Read \(session.pagesTurned) page\(session.pagesTurned == 1 ? "" : "s") of “\(book.title)”",
                detail: minutes > 0 ? "\(minutes) min session" : "short session",
                book: book,
                in: modelContext
            )
            AchievementEngine.evaluate(in: modelContext)
        }
        modelContext.saveChanges()
    }
}
