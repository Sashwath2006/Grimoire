//
//  InspectorSidebar.swift
//  Grimoire
//
//  Right-hand tabbed inspector: Bookmarks + Table of Contents.
//

import SwiftUI
import SwiftData
import PDFKit

struct InspectorSidebar: View {

    enum Tab: String, CaseIterable, Identifiable {
        case bookmarks
        case contents

        var id: String { rawValue }

        var label: String {
            switch self {
            case .bookmarks: return "Bookmarks"
            case .contents: return "Contents"
            }
        }

        var systemImage: String {
            switch self {
            case .bookmarks: return "bookmark"
            case .contents: return "list.bullet.indent"
            }
        }
    }

    let book: Book
    @ObservedObject var controller: ReaderController

    @Environment(\.modelContext) private var modelContext
    @State private var selectedTab: Tab = .bookmarks

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $selectedTab) {
                ForEach(Tab.allCases) { tab in
                    Label(tab.label, systemImage: tab.systemImage).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(10)

            Divider()

            switch selectedTab {
            case .bookmarks:
                bookmarksList
            case .contents:
                contentsList
            }
        }
        .frame(width: 280)
        .background(.bar)
    }

    // MARK: - Bookmarks

    private var sortedBookmarks: [Bookmark] {
        book.bookmarks.sorted { $0.pageIndex < $1.pageIndex }
    }

    @ViewBuilder
    private var bookmarksList: some View {
        if sortedBookmarks.isEmpty {
            emptyState(
                title: "No Bookmarks",
                message: "Press ⌘D while reading to bookmark the current page.",
                systemImage: "bookmark.slash"
            )
        } else {
            List {
                ForEach(sortedBookmarks) { bookmark in
                    BookmarkRow(
                        bookmark: bookmark,
                        onJump: { controller.go(toPageIndex: bookmark.pageIndex) },
                        onDelete: { delete(bookmark) }
                    )
                }
            }
            .listStyle(.inset)
        }
    }

    private func delete(_ bookmark: Bookmark) {
        modelContext.delete(bookmark)
        modelContext.saveChanges()
    }

    // MARK: - Contents

    @ViewBuilder
    private var contentsList: some View {
        if controller.outline.isEmpty {
            emptyState(
                title: "No Table of Contents",
                message: "This PDF does not include an embedded outline.",
                systemImage: "list.bullet.rectangle"
            )
        } else {
            List(controller.outline) { item in
                Button {
                    if let pageIndex = item.pageIndex {
                        controller.go(toPageIndex: pageIndex)
                    }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(item.label)
                            .font(.callout)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        if let pageIndex = item.pageIndex {
                            Text("\(pageIndex + 1)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.leading, CGFloat(item.level) * 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .listStyle(.inset)
        }
    }

    // MARK: - Empty State

    private func emptyState(title: String, message: String, systemImage: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 28))
                .foregroundStyle(.tertiary)
            Text(title)
                .font(.headline)
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Bookmark Row

private struct BookmarkRow: View {

    @Bindable var bookmark: Bookmark
    let onJump: () -> Void
    let onDelete: () -> Void

    @State private var isEditingNote = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Button(action: onJump) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(bookmark.title)
                            .font(.callout.weight(.medium))
                            .lineLimit(1)
                        Text(bookmark.pageLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Delete bookmark")
            }

            if isEditingNote {
                TextField(
                    "Note",
                    text: Binding(
                        get: { bookmark.note ?? "" },
                        set: { bookmark.note = $0.isEmpty ? nil : $0 }
                    ),
                    axis: .vertical
                )
                .textFieldStyle(.roundedBorder)
                .font(.caption)
                .lineLimit(1...4)
            } else if let note = bookmark.note, !note.isEmpty {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }

            Button(isEditingNote ? "Done" : (bookmark.note?.isEmpty == false ? "Edit Note" : "Add Note")) {
                isEditingNote.toggle()
            }
            .buttonStyle(.link)
            .font(.caption)
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive, action: onDelete) {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}
