//
//  ContentView.swift
//  Grimoire
//
//  Steam-style shell: uppercase top nav, library sidebar, hero detail or
//  capsule grid, and a persistent bottom status bar for imports.
//

import SwiftUI
import SwiftData
import AppKit
import UniformTypeIdentifiers

enum TopSection: String, CaseIterable, Identifiable {
    case library
    case insights
    case playlists

    var id: String { rawValue }
    var label: String { rawValue.uppercased() }
}

struct ContentView: View {

    @Environment(\.modelContext) private var modelContext

    @Query(sort: \Book.dateAdded, order: .reverse) private var books: [Book]
    @Query(sort: \Playlist.createdAt) private var playlists: [Playlist]
    @Query private var sessions: [ReadingSession]

    @State private var section: TopSection = .library
    @State private var selection: Book?
    @State private var openedBook: Book?
    @State private var layout: LibraryLayout = .list
    @State private var searchText = ""

    // Import state
    @State private var isFileImporterPresented = false
    @State private var isFolderImporterPresented = false
    @State private var isDropTargeted = false
    @State private var isImporting = false
    @State private var importCompleted = 0
    @State private var importTotal = 0
    @State private var duplicateReport: ImportResult?
    @State private var pendingDuplicateURLs: [URL] = []
    @State private var importErrorMessage: String?
    @State private var isCreatingPlaylist = false

    var body: some View {
        NavigationStack {
            Group {
                if let book = openedBook {
                    ReaderContainerView(book: book) {
                        // finishSession() already evaluates on the way out;
                        // evaluating again here doubled the work per close.
                        openedBook = nil
                    }
                } else {
                    shell
                }
            }
            .background(SteamTheme.canvas)
        }
        .frame(minWidth: 1000, minHeight: 680)
        .onAppear { bootstrap() }
        .fileImporter(
            isPresented: $isFileImporterPresented,
            allowedContentTypes: [.pdf],
            allowsMultipleSelection: true
        ) { handleImporterResult($0) }
        .fileImporter(
            isPresented: $isFolderImporterPresented,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: true
        ) { handleImporterResult($0) }
        .sheet(isPresented: $isCreatingPlaylist) {
            PlaylistCreationSheet { name, icon in
                let playlist = Playlist(name: name, iconName: icon)
                modelContext.insert(playlist)
                modelContext.saveChanges()
            }
        }
        .alert(
            duplicateAlertTitle,
            isPresented: Binding(
                get: { duplicateReport != nil },
                set: { if !$0 { dismissDuplicateReport() } }
            )
        ) {
            Button("OK", role: .cancel) { dismissDuplicateReport() }
            if !pendingDuplicateURLs.isEmpty {
                Button("Import Anyway") {
                    let urls = pendingDuplicateURLs
                    dismissDuplicateReport()
                    importURLs(urls, allowDuplicates: true)
                }
            }
        } message: {
            Text(duplicateAlertMessage)
        }
        .alert(
            "Import Problem",
            isPresented: Binding(
                get: { importErrorMessage != nil },
                set: { if !$0 { importErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { importErrorMessage = nil }
        } message: {
            Text(importErrorMessage ?? "")
        }
    }

    // MARK: - Shell

    private var shell: some View {
        VStack(spacing: 0) {
            topNav

            HStack(spacing: 0) {
                if section == .library {
                    SteamSidebarView(
                        books: books,
                        selection: $selection,
                        layout: $layout,
                        searchText: $searchText
                    )
                }
                mainArea
            }
            .frame(maxHeight: .infinity)

            ImportStatusBar(
                isImporting: isImporting,
                completed: importCompleted,
                total: importTotal,
                duplicatesSkipped: duplicateReport?.duplicates.count ?? 0,
                libraryCount: books.count,
                hoursRead: totalSeconds / 3600
            )
        }
        .background(SteamTheme.canvas)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(SteamTheme.accent, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
    }

    private var topNav: some View {
        HStack(spacing: 22) {
            HStack(spacing: 3) {
                navArrow("chevron.left", enabled: selection != nil)
                navArrow("chevron.right", enabled: false)
            }

            HStack(spacing: 22) {
                ForEach(TopSection.allCases) { item in
                    Button {
                        section = item
                    } label: {
                        Text(item.label)
                            .font(.system(size: 12.5, weight: .bold))
                            .tracking(0.7)
                            .foregroundStyle(section == item ? SteamTheme.bright : SteamTheme.dim)
                            .padding(.bottom, 3)
                            .overlay(alignment: .bottom) {
                                if section == item {
                                    Rectangle().fill(SteamTheme.accent).frame(height: 2)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer()

            Menu {
                Button("Import PDFs…") { isFileImporterPresented = true }
                    .keyboardShortcut("i", modifiers: .command)
                Button("Import Folder…") { isFolderImporterPresented = true }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
            } label: {
                Label("ADD BOOKS", systemImage: "plus")
                    .font(.system(size: 11.5, weight: .bold))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(isImporting)

            Text("\(books.count) BOOKS · \(Format.hours(totalSeconds)) HRS")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(SteamTheme.muted)

            RoundedRectangle(cornerRadius: 3)
                .fill(LinearGradient(colors: [Color(rgb: 0x4B6F9C), SteamTheme.selection],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 23, height: 23)
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.black, lineWidth: 1))
        }
        .padding(.horizontal, 14)
        .frame(height: SteamTheme.chromeHeight)
        .background(SteamTheme.chrome)
        .overlay(alignment: .bottom) { Rectangle().fill(.black).frame(height: 1) }
    }

    private func navArrow(_ symbol: String, enabled: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(enabled ? SteamTheme.text : SteamTheme.dim)
            .frame(width: 22, height: 22)
            .background(enabled ? SteamTheme.raised : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 3))
    }

    // MARK: - Main area

    @ViewBuilder
    private var mainArea: some View {
        switch section {
        case .library:
            if layout == .grid {
                CapsuleGridView(
                    books: filteredBooks,
                    onSelect: { selection = $0; layout = .list },
                    onOpen: { open($0) },
                    onImport: { isFileImporterPresented = true }
                )
            } else if let book = selection ?? filteredBooks.first {
                BookDetailView(
                    book: book,
                    allBooks: books,
                    onRead: { open($0) },
                    onSelect: { selection = $0 }
                )
            } else {
                CapsuleGridView(
                    books: [],
                    onSelect: { _ in },
                    onOpen: { _ in },
                    onImport: { isFileImporterPresented = true }
                )
            }

        case .insights:
            InsightsView()

        case .playlists:
            PlaylistsView(
                playlists: playlists,
                books: books,
                onCreate: { isCreatingPlaylist = true },
                onSelect: { book in
                    selection = book
                    section = .library
                    layout = .list
                }
            )
        }
    }

    private var filteredBooks: [Book] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return books }
        return books.filter { $0.matches(query: query) }
    }

    private var totalSeconds: TimeInterval {
        sessions.reduce(0) { $0 + $1.durationSeconds }
    }

    // MARK: - Actions

    private func bootstrap() {
        AchievementEngine.evaluate(in: modelContext)
        if selection == nil { selection = books.first }
    }

    private func open(_ book: Book) {
        selection = book
        openedBook = book
    }

    // MARK: - Import

    private func handleImporterResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls): importURLs(urls)
        case .failure(let error): importErrorMessage = error.localizedDescription
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let identifier = UTType.fileURL.identifier
        let matching = providers.filter { $0.hasItemConformingToTypeIdentifier(identifier) }
        guard !matching.isEmpty else { return false }

        Task { @MainActor in
            var urls: [URL] = []
            for provider in matching {
                if let item = try? await provider.loadItem(forTypeIdentifier: identifier),
                   let url = Self.url(from: item) {
                    // PDFImportService.collectPDFURLs owns the filtering rules
                    // (recursion, hidden files, package descendants).
                    urls.append(url)
                }
            }
            importURLs(urls)
        }
        return true
    }

    private static func url(from item: NSSecureCoding?) -> URL? {
        if let data = item as? Data { return URL(dataRepresentation: data, relativeTo: nil) }
        if let url = item as? URL { return url }
        if let string = item as? String { return URL(string: string) }
        return nil
    }

    private func importURLs(_ urls: [URL], allowDuplicates: Bool = false) {
        guard !urls.isEmpty, !isImporting else { return }

        Task { @MainActor in
            isImporting = true
            importCompleted = 0
            importTotal = 0

            let result = await PDFImportService.importPDFs(
                at: urls,
                into: modelContext,
                allowDuplicates: allowDuplicates
            ) { completed, total in
                importCompleted = completed
                importTotal = total
            }

            isImporting = false

            if !result.imported.isEmpty {
                ActivityLog.record(
                    .imported,
                    title: "Imported \(Format.plural(result.imported.count, "book"))",
                    detail: result.duplicates.isEmpty
                        ? ""
                        : "\(Format.plural(result.duplicates.count, "duplicate")) skipped",
                    book: result.imported.first,
                    in: modelContext
                )
                AchievementEngine.evaluate(in: modelContext)
                if selection == nil { selection = result.imported.first }
            }

            if result.hasDuplicates {
                duplicateReport = result
                pendingDuplicateURLs = allowDuplicates ? [] : urls
            } else if !result.errors.isEmpty {
                importErrorMessage = result.errorDetail
            }
        }
    }

    private var duplicateAlertTitle: String {
        guard let report = duplicateReport else { return "Duplicates Found" }
        let n = report.duplicates.count
        return n == 1 ? "1 Duplicate Skipped" : "\(n) Duplicates Skipped"
    }

    private var duplicateAlertMessage: String {
        guard let report = duplicateReport else { return "" }
        var text = report.summary
        text += "\n\nMatched by content, so renamed copies are still detected:\n\n"
        text += report.duplicateDetail
        if !pendingDuplicateURLs.isEmpty {
            text += "\n\nChoose “Import Anyway” to add them as separate copies."
        }
        return text
    }

    private func dismissDuplicateReport() {
        duplicateReport = nil
        pendingDuplicateURLs = []
    }
}
