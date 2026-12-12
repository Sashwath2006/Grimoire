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
    @State private var importingTitle = ""
    @State private var lastDuplicateCount = 0
    @State private var duplicateReport: ImportResult?
    @State private var pendingDuplicateURLs: [URL] = []
    @State private var importErrorMessage: String?
    @State private var isCreatingPlaylist = false

    var body: some View {
        NavigationStack {
            Group {
                if let book = openedBook {
                    ReaderContainerView(book: book) {
                        openedBook = nil
                        AchievementEngine.evaluate(in: modelContext)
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
                try? modelContext.save()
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
                currentTitle: importingTitle,
                duplicatesSkipped: lastDuplicateCount,
                libraryCount: books.count,
                hoursRead: totalHours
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

            Text("\(books.count) BOOKS · \(String(format: "%.1f", totalHours)) HRS")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(SteamTheme.muted)

            RoundedRectangle(cornerRadius: 3)
                .fill(LinearGradient(colors: [Color(rgb: 0x4B6F9C), SteamTheme.selection],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 23, height: 23)
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.black, lineWidth: 1))
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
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
        let query = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return books }
        return books.filter {
            $0.title.lowercased().contains(query) || $0.author.lowercased().contains(query)
        }
    }

    private var totalHours: Double {
        sessions.reduce(0) { $0 + $1.durationSeconds } / 3600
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
                    var isDirectory: ObjCBool = false
                    let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
                    if exists, isDirectory.boolValue || url.pathExtension.lowercased() == "pdf" {
                        urls.append(url)
                    }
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
            importingTitle = "Scanning…"
            lastDuplicateCount = 0

            let result = await PDFImportService.importPDFs(
                at: urls,
                into: modelContext,
                allowDuplicates: allowDuplicates
            ) { completed, total in
                importCompleted = completed
                importTotal = total
            }

            isImporting = false
            lastDuplicateCount = result.duplicates.count

            if !result.imported.isEmpty {
                ActivityLog.record(
                    .imported,
                    title: "Imported \(result.imported.count) book\(result.imported.count == 1 ? "" : "s")",
                    detail: result.duplicates.isEmpty
                        ? ""
                        : "\(result.duplicates.count) duplicate\(result.duplicates.count == 1 ? "" : "s") skipped",
                    book: result.imported.first,
                    in: modelContext
                )
                AchievementEngine.evaluate(in: modelContext)
                if selection == nil { selection = result.imported.first }
            }

            if result.hasDuplicates {
                duplicateReport = result
                pendingDuplicateURLs = allowDuplicates ? [] : urls
            } else if let firstError = result.errors.first {
                importErrorMessage = firstError.localizedDescription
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

// MARK: - Insights

struct InsightsView: View {

    @Environment(\.modelContext) private var modelContext
    @Query private var books: [Book]
    @Query private var sessions: [ReadingSession]
    @Query private var achievements: [Achievement]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 0) {
                    tile("\(books.count)", "Books")
                    tile("\(books.filter { $0.status == .finished }.count)", "Finished")
                    tile(String(format: "%.1f", hours), "Hours Read")
                    tile("\(sessions.count)", "Sessions")
                    tile("\(streak)", "Day Streak")
                }
                .background(SteamTheme.panel)
                .overlay(alignment: .bottom) { Rectangle().fill(.black).frame(height: 1) }

                SteamPanel(
                    title: "All Milestones",
                    trailing: "\(achievements.filter(\.isUnlocked).count) of \(AchievementEngine.definitions.count)"
                ) {
                    VStack(spacing: 0) {
                        ForEach(achievements.sorted { $0.isUnlocked && !$1.isUnlocked }) { item in
                            HStack(spacing: 11) {
                                Image(systemName: item.symbolName)
                                    .font(.system(size: 15))
                                    .foregroundStyle(item.isUnlocked ? SteamTheme.accent : SteamTheme.dim)
                                    .frame(width: 36, height: 36)
                                    .background(item.isUnlocked ? SteamTheme.selection : Color(rgb: 0x141E28))
                                    .clipShape(RoundedRectangle(cornerRadius: SteamTheme.radius))
                                    .opacity(item.isUnlocked ? 1 : 0.45)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(item.isUnlocked ? SteamTheme.bright : SteamTheme.muted)
                                    Text(item.detail)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(SteamTheme.dim)
                                    SteamProgressBar(fraction: item.fraction, height: 3)
                                        .frame(maxWidth: 240)
                                }
                                Spacer()
                                Text(item.progressLabel)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(item.isUnlocked ? SteamTheme.accent : SteamTheme.dim)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(.white.opacity(0.045)).frame(height: 1)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 20)
        }
        .background(SteamTheme.canvas)
        .onAppear { AchievementEngine.evaluate(in: modelContext) }
    }

    private var hours: Double { sessions.reduce(0) { $0 + $1.durationSeconds } / 3600 }
    private var streak: Int { AchievementEngine.currentStreak(from: sessions, calendar: .current) }

    private func tile(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 20, weight: .bold).monospacedDigit())
                .foregroundStyle(SteamTheme.bright)
            Text(label.uppercased())
                .font(.system(size: 9.5, weight: .medium))
                .tracking(0.7)
                .foregroundStyle(SteamTheme.dim)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .overlay(alignment: .trailing) { Rectangle().fill(.black.opacity(0.45)).frame(width: 1) }
    }
}

// MARK: - Playlists

struct PlaylistsView: View {

    let playlists: [Playlist]
    let books: [Book]
    var onCreate: () -> Void
    var onSelect: (Book) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("PLAYLISTS")
                        .font(.system(size: 13, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(Color(rgb: 0xDFE8EF))
                    Spacer()
                    Button(action: onCreate) {
                        Text("＋  NEW PLAYLIST")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 15)
                            .padding(.vertical, 7)
                            .background(SteamTheme.playGradient)
                            .clipShape(RoundedRectangle(cornerRadius: SteamTheme.radius))
                    }
                    .buttonStyle(.plain)
                }

                if playlists.isEmpty {
                    Text("No playlists yet. Create one to group books by mood, series or project.")
                        .font(.system(size: 12))
                        .foregroundStyle(SteamTheme.muted)
                        .padding(.top, 40)
                        .frame(maxWidth: .infinity)
                } else {
                    ForEach(playlists) { playlist in
                        SteamPanel(title: playlist.name, trailing: "\(playlist.books.count) books") {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 11) {
                                    ForEach(playlist.books) { book in
                                        CapsuleCard(book: book) { onSelect(book) }
                                    }
                                }
                                .padding(12)
                            }
                        }
                    }
                }
            }
            .padding(18)
        }
        .background(SteamTheme.canvas)
    }
}

// MARK: - Playlist Creation Sheet

struct PlaylistCreationSheet: View {

    var onCreate: (String, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var icon = Playlist.availableIcons.first ?? "books.vertical"

    private let iconColumns = [GridItem(.adaptive(minimum: 40), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("NEW PLAYLIST")
                .font(.system(size: 14, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(SteamTheme.bright)

            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)

            Text("ICON")
                .font(.system(size: 10, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(SteamTheme.dim)

            LazyVGrid(columns: iconColumns, spacing: 8) {
                ForEach(Playlist.availableIcons, id: \.self) { symbol in
                    Button { icon = symbol } label: {
                        Image(systemName: symbol)
                            .font(.system(size: 15))
                            .foregroundStyle(icon == symbol ? SteamTheme.accent : SteamTheme.muted)
                            .frame(width: 34, height: 34)
                            .background(icon == symbol ? SteamTheme.selection : SteamTheme.raised)
                            .clipShape(RoundedRectangle(cornerRadius: SteamTheme.radius))
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Create") {
                    onCreate(name.trimmingCharacters(in: .whitespaces), icon)
                    dismiss()
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 330)
        .background(SteamTheme.canvas)
    }
}
