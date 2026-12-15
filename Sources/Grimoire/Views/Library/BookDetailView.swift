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

    @Query(
        FetchDescriptor<ActivityEvent>(
            predicate: nil,
            sortBy: [SortDescriptor(\ActivityEvent.date, order: .reverse)]
        ),
        animation: .default
    ) private var events: [ActivityEvent]

    /// Feeds the streak stat without an imperative fetch inside the body.
    @Query private var sessions: [ReadingSession]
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
                ForEach(playlists, id: \.persistentModelID) { playlist in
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
            ForEach(ReadingStatus.allCases) { status in
                Button("Mark as \(status.displayName)", systemImage: status.systemImage) {
                    setStatus(status)
                }
                .disabled(book.status == status)
            }

            Divider()

            Button("Re-check PDF", systemImage: "stethoscope") {
                let result = book.refreshDiagnosis()
                modelContext.saveChanges()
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
        modelContext.saveChanges()
    }

    private func setStatus(_ status: ReadingStatus) {
        guard book.apply(status) else { return }

        if status == .finished {
            ActivityLog.record(
                .finished,
                title: "Finished “\(book.title)”",
                detail: "\(book.totalPages) pages",
                book: book,
                in: modelContext
            )
        }
        modelContext.saveChanges()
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
                    modelContext.saveChanges()
                    ActivityLog.record(
                        .normalized,
                        title: "Normalized “\(book.title)”",
                        detail: result.after.shortLabel,
                        book: book,
                        in: modelContext
                    )
                    AchievementEngine.evaluate(in: modelContext)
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
            + Format.shortDate(book.dateAdded)
    }

    private var lastReadLine: String {
        guard book.lastReadPageIndex > 0 else { return "Not started yet" }
        let last = book.sessions.map(\.startTime).max()
        let when = last.map { Format.relativeDate($0, full: true) } ?? "—"
        var line = "Last read \(when) · page \(book.lastReadPageIndex + 1)"
        if book.hasValidFinePosition, let snippet = book.lastReadSnippet {
            let marker = book.lastReadIsManual ? "📍" : "·"
            line += " \(marker) “\(snippet)”"
        }
        return line
    }

    // MARK: - Stats

    private var statsStrip: some View {
        // `totalSecondsRead` walks the sessions relationship, so read it once
        // rather than once per tile.
        let seconds = book.totalSecondsRead
        let sessionCount = book.sessions.count

        return HStack(spacing: 0) {
            SteamStatTile(value: Format.hours(seconds), unit: "hrs", label: "Time Read")
            SteamStatTile(value: "\(Format.percent(book.progressPercentage))", unit: "%", label: "Progress")
            SteamStatTile(value: "\(book.lastReadPageIndex + 1)", unit: "/\(book.totalPages)", label: "Pages")
            SteamStatTile(value: "\(book.bookmarks.count)", label: "Bookmarks")
            SteamStatTile(value: "\(sessionCount)", label: "Sessions")
            SteamStatTile(value: "\(streakDays)", unit: "d", label: "Streak")
            SteamStatTile(value: avgSession(seconds: seconds, count: sessionCount), unit: "min", label: "Avg Session")
        }
        .background(SteamTheme.panel)
        .overlay(alignment: .top) { Rectangle().fill(.black).frame(height: 1) }
        .overlay(alignment: .bottom) { Rectangle().fill(.black).frame(height: 1) }
    }

    private var streakDays: Int {
        AchievementEngine.currentStreak(from: sessions, calendar: .current)
    }

    private func avgSession(seconds: TimeInterval, count: Int) -> String {
        guard count > 0 else { return "0" }
        return String(format: "%.0f", seconds / Double(count) / 60)
    }

    // MARK: - Milestones

    private var sortedAchievements: [Achievement] {
        AchievementEngine.ordered(achievements)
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
                        : [SteamTheme.badgeLocked, SteamTheme.badgeLocked],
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
                                    .foregroundStyle(SteamTheme.listText)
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
                            Rectangle().fill(SteamTheme.hairline).frame(height: 1)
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
                    .foregroundStyle(SteamTheme.listText)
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
        return "\(Format.percent(book.progressPercentage))% · "
            + "\(Format.hours(book.totalSecondsRead)) hrs"
    }
}
