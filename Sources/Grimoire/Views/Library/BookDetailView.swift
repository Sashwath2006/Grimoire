//
//  BookDetailView.swift
//  Grimoire
//
//  Steam's game detail page: hero art, big green CTA, stats strip,
//  achievements, activity feed and the "Jump Back In" capsule shelf.
//

import SwiftUI
import SwiftData
import PDFKit

struct BookDetailView: View {

    @Bindable var book: Book
    let allBooks: [Book]
    var onRead: (Book) -> Void
    var onSelect: (Book) -> Void

    @Environment(\.modelContext) private var modelContext

    @Query(sort: \ActivityEvent.date, order: .reverse) private var events: [ActivityEvent]
    @Query private var achievements: [Achievement]
    @Query private var goals: [ReadingGoal]
    @Query(sort: \Playlist.createdAt) private var playlists: [Playlist]

    @State private var isNormalizing = false
    @State private var actionMessage: String?
    @State private var confirmDelete = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero
                statsStrip
                HStack(alignment: .top, spacing: 14) {
                    milestonesPanel
                    activityPanel
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)

                shelf
                    .padding(.top, 16)
                    .padding(.bottom, 20)
            }
        }
        .background(SteamTheme.canvas)
        .alert(
            "Grimoire",
            isPresented: Binding(
                get: { actionMessage != nil },
                set: { if !$0 { actionMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { actionMessage = nil }
        } message: {
            Text(actionMessage ?? "")
        }
        .confirmationDialog(
            "Delete “\(book.title)”?",
            isPresented: $confirmDelete,
            titleVisibility: .visible
        ) {
            Button("Delete Book and File", role: .destructive) {
                PDFImportService.delete(book, from: modelContext)
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("The imported copy is removed from Application Support. Your original file is untouched.")
        }
    }

    // MARK: - Hero

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            SteamTheme.placeholderGradient(for: book.title)
                .frame(height: 236)
                .overlay(
                    LinearGradient(
                        colors: [.clear, SteamTheme.canvas.opacity(0.97)],
                        startPoint: .init(x: 0.5, y: 0.32),
                        endPoint: .bottom
                    )
                )

            HStack(alignment: .bottom, spacing: 20) {
                CoverArt(data: book.coverImageData, title: book.title)
                    .frame(width: 118, height: 176)
                    .shadow(color: .black.opacity(0.6), radius: 9, y: 6)

                VStack(alignment: .leading, spacing: 0) {
                    Text(book.title)
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(SteamTheme.bright)
                        .lineLimit(2)

                    Text(heroSubtitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(SteamTheme.muted)
                        .padding(.top, 3)

                    HStack(spacing: 13) {
                        Button {
                            onRead(book)
                        } label: {
                            Text(book.lastReadPageIndex > 0 ? "▶  CONTINUE READING" : "▶  START READING")
                                .font(.system(size: 13.5, weight: .bold))
                                .tracking(0.4)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 27)
                                .padding(.vertical, 10)
                                .background(SteamTheme.playGradient)
                                .clipShape(RoundedRectangle(cornerRadius: SteamTheme.radius))
                                .shadow(color: .black.opacity(0.45), radius: 3, y: 2)
                        }
                        .buttonStyle(.plain)

                        playlistMenu
                        moreMenu

                        VStack(alignment: .leading, spacing: 1) {
                            Text(lastReadLine)
                                .font(.system(size: 11))
                                .foregroundStyle(SteamTheme.muted)
                            if book.needsAttention, let diagnosis = book.diagnosis {
                                Text("⚠ \(diagnosis.shortLabel)")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(SteamTheme.warning)
                            }
                        }
                    }
                    .padding(.top, 13)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
        .frame(height: 236)
        .clipped()
    }

    private func ghostButton(_ symbol: String, _ label: String?) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 11))
            if let label { Text(label).font(.system(size: 12.5)) }
        }
        .foregroundStyle(SteamTheme.text)
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
        .background(.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: SteamTheme.radius))
        .overlay(
            RoundedRectangle(cornerRadius: SteamTheme.radius)
                .strokeBorder(.white.opacity(0.12), lineWidth: 1)
        )
    }

    // MARK: - Hero menus

    private var playlistMenu: some View {
        Menu {
            if playlists.isEmpty {
                Text("No playlists yet")
            } else {
                ForEach(playlists) { playlist in
                    Button {
                        toggle(playlist)
                    } label: {
                        Label(
                            playlist.name,
                            systemImage: playlist.books.contains { $0.id == book.id }
                                ? "checkmark" : playlist.iconName
                        )
                    }
                }
            }
        } label: {
            ghostButton("plus", "Playlist")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private var moreMenu: some View {
        Menu {
            Button("Mark as Finished", systemImage: "checkmark.circle") {
                setStatus(.finished)
            }
            .disabled(book.status == .finished)

            Button("Mark as Currently Reading", systemImage: "book") {
                setStatus(.reading)
            }
            .disabled(book.status == .reading)

            Button("Mark as Up Next", systemImage: "clock") {
                setStatus(.upNext)
            }
            .disabled(book.status == .upNext)

            Divider()

            Button("Re-check PDF", systemImage: "stethoscope") {
                let result = book.refreshDiagnosis()
                try? modelContext.save()
                actionMessage = "Diagnosis: \(result.shortLabel)\n\n\(result.explanation)"
            }

            if book.canNormalize {
                Button(
                    isNormalizing ? "Normalizing…" : "Normalize PDF…",
                    systemImage: "wand.and.stars"
                ) {
                    normalize()
                }
                .disabled(isNormalizing || !PDFNormalizationService.isAvailable)

                if !PDFNormalizationService.isAvailable {
                    Text("Requires Ghostscript")
                }
            }

            Divider()

            Button("Delete…", systemImage: "trash", role: .destructive) {
                confirmDelete = true
            }
        } label: {
            ghostButton("ellipsis", nil)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    // MARK: - Hero actions

    private func toggle(_ playlist: Playlist) {
        if let index = playlist.books.firstIndex(where: { $0.id == book.id }) {
            playlist.books.remove(at: index)
        } else {
            playlist.books.append(book)
        }
        try? modelContext.save()
    }

    private func setStatus(_ status: ReadingStatus) {
        book.status = status
        if status == .finished, book.totalPages > 0 {
            book.lastReadPageIndex = book.totalPages - 1
            ActivityLog.record(
                .finished,
                title: "Marked “\(book.title)” as finished",
                book: book,
                in: modelContext
            )
        }
        try? modelContext.save()
        AchievementEngine.evaluate(in: modelContext)
    }

    private func normalize() {
        guard !isNormalizing else { return }
        isNormalizing = true
        let url = book.fileURL

        Task {
            let outcome: Result<(before: PDFDiagnosis, after: PDFDiagnosis), Error> =
                await Task.detached(priority: .userInitiated) {
                    do { return .success(try PDFNormalizationService.normalize(fileURL: url)) }
                    catch { return .failure(error) }
                }.value

            await MainActor.run {
                isNormalizing = false
                switch outcome {
                case .success(let result):
                    book.diagnosis = result.after
                    book.normalizedAt = .now
                    if let doc = PDFDocument(url: url) {
                        book.coverImageData = PDFImportService.renderCover(from: doc)
                        book.totalPages = doc.pageCount
                    }
                    book.contentHash = PDFImportService.contentHash(of: url)
                    try? modelContext.save()
                    ActivityLog.record(
                        .normalized,
                        title: "Normalized “\(book.title)”",
                        detail: result.after.shortLabel,
                        book: book,
                        in: modelContext
                    )
                    actionMessage = result.after.isProblem
                        ? "Normalized, but issues remain: \(result.after.shortLabel)"
                        : "Normalized successfully — font warnings resolved."
                case .failure(let error):
                    actionMessage = error.localizedDescription
                }
            }
        }
    }

    private var heroSubtitle: String {
        "\(book.author) · \(book.totalPages) pages · Added "
            + book.dateAdded.formatted(.dateTime.day().month(.abbreviated))
    }

    private var lastReadLine: String {
        guard book.lastReadPageIndex > 0 else { return "Not started yet" }
        let last = book.sessions.map(\.startTime).max()
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        let when = last.map { formatter.localizedString(for: $0, relativeTo: .now) } ?? "—"
        return "Last read \(when) · page \(book.lastReadPageIndex + 1)"
    }

    // MARK: - Stats

    private var statsStrip: some View {
        HStack(spacing: 0) {
            statTile(String(format: "%.1f", book.totalSecondsRead / 3600), "hrs", "Time Read")
            statTile("\(Int(book.progressPercentage * 100))", "%", "Progress")
            statTile("\(book.lastReadPageIndex + 1)", "/\(book.totalPages)", "Pages")
            statTile("\(book.bookmarks.count)", nil, "Bookmarks")
            statTile("\(book.sessions.count)", nil, "Sessions")
            statTile("\(streakDays)", "d", "Streak")
            statTile(avgSession, "min", "Avg Session")
        }
        .background(SteamTheme.panel)
        .overlay(alignment: .top) { Rectangle().fill(.black).frame(height: 1) }
        .overlay(alignment: .bottom) { Rectangle().fill(.black).frame(height: 1) }
    }

    private func statTile(_ value: String, _ unit: String?, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 18, weight: .bold).monospacedDigit())
                    .foregroundStyle(SteamTheme.bright)
                if let unit {
                    Text(unit)
                        .font(.system(size: 10.5))
                        .foregroundStyle(SteamTheme.muted)
                }
            }
            Text(label.uppercased())
                .font(.system(size: 9.5, weight: .medium))
                .tracking(0.7)
                .foregroundStyle(SteamTheme.dim)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 15)
        .padding(.vertical, 11)
        .overlay(alignment: .trailing) {
            Rectangle().fill(.black.opacity(0.45)).frame(width: 1)
        }
    }

    private var streakDays: Int {
        AchievementEngine.currentStreak(
            from: (try? modelContext.fetch(FetchDescriptor<ReadingSession>())) ?? [],
            calendar: .current
        )
    }

    private var avgSession: String {
        guard !book.sessions.isEmpty else { return "0" }
        let avg = book.totalSecondsRead / Double(book.sessions.count) / 60
        return String(format: "%.0f", avg)
    }

    // MARK: - Milestones

    private var sortedAchievements: [Achievement] {
        let order = Dictionary(
            uniqueKeysWithValues: AchievementEngine.definitions
                .enumerated().map { ($0.element.identifier, $0.offset) }
        )
        return achievements.sorted { lhs, rhs in
            if lhs.isUnlocked != rhs.isUnlocked { return lhs.isUnlocked }
            return (order[lhs.identifier] ?? 99) < (order[rhs.identifier] ?? 99)
        }
    }

    private var milestonesPanel: some View {
        SteamPanel(
            title: "Milestones",
            trailing: "\(achievements.filter(\.isUnlocked).count) of \(AchievementEngine.definitions.count) unlocked"
        ) {
            VStack(alignment: .leading, spacing: 11) {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.fixed(46), spacing: 9), count: 6),
                    alignment: .leading, spacing: 9
                ) {
                    ForEach(sortedAchievements) { achievement in
                        badge(achievement)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("\(currentYear) Reading Goal")
                            .font(.system(size: 10.5))
                            .foregroundStyle(SteamTheme.dim)
                        Spacer()
                        Text("\(finishedCount) / \(goalTarget) books")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(SteamTheme.text)
                    }
                    SteamProgressBar(
                        fraction: goalTarget > 0 ? Double(finishedCount) / Double(goalTarget) : 0,
                        height: 5
                    )
                }
            }
            .padding(12)
        }
    }

    private func badge(_ achievement: Achievement) -> some View {
        Image(systemName: achievement.symbolName)
            .font(.system(size: 17))
            .foregroundStyle(achievement.isUnlocked ? SteamTheme.accent : SteamTheme.dim)
            .frame(width: 46, height: 46)
            .background(
                LinearGradient(
                    colors: achievement.isUnlocked
                        ? [SteamTheme.selection, Color(rgb: 0x1B3348)]
                        : [Color(rgb: 0x141E28), Color(rgb: 0x141E28)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: SteamTheme.radius))
            .overlay(
                RoundedRectangle(cornerRadius: SteamTheme.radius)
                    .strokeBorder(
                        achievement.isUnlocked
                            ? SteamTheme.accent.opacity(0.35)
                            : .white.opacity(0.07),
                        lineWidth: 1
                    )
            )
            .shadow(
                color: achievement.isUnlocked ? SteamTheme.accent.opacity(0.18) : .clear,
                radius: 6
            )
            .opacity(achievement.isUnlocked ? 1 : 0.42)
            .help("\(achievement.title) — \(achievement.detail) (\(achievement.progressLabel))")
    }

    private var currentYear: Int { Calendar.current.component(.year, from: .now) }
    private var finishedCount: Int { allBooks.filter { $0.status == .finished }.count }
    private var goalTarget: Int {
        goals.first(where: { $0.year == currentYear })?.targetBooksCount ?? 12
    }

    // MARK: - Activity

    private var activityPanel: some View {
        SteamPanel(title: "Recent Activity", trailing: "Latest \(min(events.count, 5))") {
            VStack(alignment: .leading, spacing: 0) {
                if events.isEmpty {
                    Text("No activity yet — open a book to start tracking.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(SteamTheme.dim)
                        .padding(12)
                } else {
                    ForEach(Array(events.prefix(5))) { event in
                        HStack(alignment: .top, spacing: 9) {
                            Group {
                                if let data = event.thumbnailData, let image = NSImage(data: data) {
                                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                                } else {
                                    ZStack {
                                        Rectangle().fill(SteamTheme.selection)
                                        Image(systemName: event.kind.symbolName)
                                            .font(.system(size: 10))
                                            .foregroundStyle(SteamTheme.accent)
                                    }
                                }
                            }
                            .frame(width: 24, height: 24)
                            .clipShape(RoundedRectangle(cornerRadius: 2))

                            VStack(alignment: .leading, spacing: 1) {
                                Text(event.title)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Color(rgb: 0xDFE8EF))
                                    .lineLimit(2)
                                Text(event.detail.isEmpty
                                     ? event.relativeDate
                                     : "\(event.relativeDate) · \(event.detail)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(SteamTheme.dim)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(.white.opacity(0.045)).frame(height: 1)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Shelf

    private var shelfBooks: [Book] {
        allBooks
            .filter { $0.status != .finished }
            .sorted { $0.progressPercentage > $1.progressPercentage }
    }

    private var shelf: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("JUMP BACK IN")
                    .font(.system(size: 12, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(Color(rgb: 0xDFE8EF))
                Spacer()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 11) {
                    ForEach(shelfBooks) { item in
                        CapsuleCard(book: item) { onSelect(item) }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
    }
}

// MARK: - Capsule

struct CapsuleCard: View {

    let book: Book
    var onTap: () -> Void

    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ZStack(alignment: .topLeading) {
                CoverArt(data: book.coverImageData, title: book.title)
                    .frame(width: 104, height: 154)

                if book.needsAttention {
                    Image(systemName: "exclamationmark")
                        .font(.system(size: 9, weight: .black))
                        .foregroundStyle(Color(rgb: 0x2A1A00))
                        .frame(width: 17, height: 17)
                        .background(Circle().fill(SteamTheme.warning))
                        .padding(6)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: SteamTheme.radius)
                    .strokeBorder(hovering ? SteamTheme.accent : .clear, lineWidth: 2)
            )
            .shadow(color: hovering ? SteamTheme.accent.opacity(0.3) : .black.opacity(0.5),
                    radius: hovering ? 10 : 5, y: 2)

            SteamProgressBar(fraction: book.progressPercentage, height: 2)
                .frame(width: 104)

            Text(capsuleCaption)
                .font(.system(size: 10.5))
                .foregroundStyle(SteamTheme.muted)
                .lineLimit(1)
                .frame(width: 104, alignment: .leading)
        }
        .onHover { hovering = $0 }
        .onTapGesture(perform: onTap)
    }

    private var capsuleCaption: String {
        guard book.lastReadPageIndex > 0 else { return "Not started" }
        return "\(Int(book.progressPercentage * 100))% · "
            + String(format: "%.1f hrs", book.totalSecondsRead / 3600)
    }
}
