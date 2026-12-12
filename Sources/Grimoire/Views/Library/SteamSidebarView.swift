//
//  SteamSidebarView.swift
//  Grimoire
//
//  Steam's library list: search, list/grid toggle, and books grouped by status
//  with inline progress — the direct analogue of its collection groups.
//

import SwiftUI
import SwiftData

enum LibraryLayout: String {
    case list
    case grid
}

struct SteamSidebarView: View {

    let books: [Book]
    @Binding var selection: Book?
    @Binding var layout: LibraryLayout
    @Binding var searchText: String

    var body: some View {
        VStack(spacing: 0) {
            searchRow

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: []) {
                    ForEach(ReadingStatus.allCases) { status in
                        group(
                            status.displayName,
                            books: grouped[status] ?? [],
                            dimmed: status == .finished
                        )
                    }
                }
                .padding(.bottom, 12)
            }
        }
        .frame(width: 264)
        .background(SteamTheme.panel)
        .overlay(alignment: .trailing) {
            Rectangle().fill(.black).frame(width: 1)
        }
    }

    /// One pass over the library per body evaluation instead of three.
    /// The old code re-filtered the whole list once per status group and
    /// allocated two lowercased Strings per book per pass — on every keystroke.
    private var grouped: [ReadingStatus: [Book]] {
        var buckets: [ReadingStatus: [Book]] = [:]
        for book in books where book.matches(query: searchText) {
            buckets[book.status, default: []].append(book)
        }
        for key in buckets.keys {
            buckets[key]?.sort { $0.dateAdded > $1.dateAdded }
        }
        return buckets
    }

    // MARK: Search + layout toggle

    private var searchRow: some View {
        HStack(spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(SteamTheme.dim)
                TextField("Search by title or author", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(SteamTheme.text)
            }
            .padding(.horizontal, 8)
            .frame(height: 27)
            .background(SteamTheme.sunken)
            .clipShape(RoundedRectangle(cornerRadius: SteamTheme.radius))
            .overlay(
                RoundedRectangle(cornerRadius: SteamTheme.radius)
                    .strokeBorder(.black, lineWidth: 1)
            )

            HStack(spacing: 0) {
                toggleButton(.list, symbol: "list.bullet")
                toggleButton(.grid, symbol: "square.grid.2x2.fill")
            }
            .clipShape(RoundedRectangle(cornerRadius: SteamTheme.radius))
            .overlay(
                RoundedRectangle(cornerRadius: SteamTheme.radius)
                    .strokeBorder(.black, lineWidth: 1)
            )
        }
        .padding(10)
    }

    private func toggleButton(_ value: LibraryLayout, symbol: String) -> some View {
        Button {
            layout = value
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 10.5))
                .frame(width: 26, height: 27)
                .background(layout == value ? SteamTheme.selection : SteamTheme.sunken)
                .foregroundStyle(layout == value ? SteamTheme.bright : SteamTheme.dim)
        }
        .buttonStyle(.plain)
    }

    // MARK: Groups

    @ViewBuilder
    private func group(_ title: String, books: [Book], dimmed: Bool = false) -> some View {
        if !books.isEmpty {
            SteamSectionLabel(text: title, trailing: "\(books.count)")
                .padding(.horizontal, 12)
                .padding(.top, 11)
                .padding(.bottom, 5)

            ForEach(books, id: \.persistentModelID) { book in
                SidebarBookRow(
                    book: book,
                    isSelected: selection?.id == book.id,
                    dimmed: dimmed
                )
                .onTapGesture { selection = book }
            }
        }
    }
}

// MARK: - Row

private struct SidebarBookRow: View {

    let book: Book
    let isSelected: Bool
    let dimmed: Bool

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 9) {
            CoverArt(data: book.coverImageData, title: book.title, corner: 2)
                .frame(width: 28, height: 41)

            VStack(alignment: .leading, spacing: 2) {
                Text(book.title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? SteamTheme.bright : SteamTheme.listText)
                    .lineLimit(1)

                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(book.needsAttention ? SteamTheme.warning : SteamTheme.dim)
                    .lineLimit(1)

                if book.status == .reading {
                    SteamProgressBar(fraction: book.progressPercentage, height: 2)
                        .padding(.top, 1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 5)
        .background(background)
        .opacity(dimmed && !isSelected ? 0.6 : 1)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    private var subtitle: String {
        if book.needsAttention {
            return "⚠ \(book.diagnosis?.shortLabel ?? "Issue") · \(book.totalPages) p"
        }
        switch book.status {
        case .reading:
            return "p. \(book.lastReadPageIndex + 1) / \(book.totalPages) · \(Format.percent(book.progressPercentage))%"
        case .upNext:
            return "\(book.totalPages) pages"
        case .finished:
            return book.dateFinished.map {
                "Completed " + Format.shortDate($0)
            } ?? "Completed"
        }
    }

    @ViewBuilder
    private var background: some View {
        if isSelected {
            LinearGradient(
                colors: [SteamTheme.selection, Color(rgb: 0x1F3A4F)],
                startPoint: .leading, endPoint: .trailing
            )
            .overlay(alignment: .leading) {
                Rectangle().fill(SteamTheme.accent).frame(width: 3)
            }
        } else if hovering {
            SteamTheme.raised
        } else {
            Color.clear
        }
    }
}
