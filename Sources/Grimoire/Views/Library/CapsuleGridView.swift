//
//  CapsuleGridView.swift
//  Grimoire
//
//  Steam's grid-of-capsules library view, toggled from the sidebar.
//

import SwiftUI

struct CapsuleGridView: View {

    let books: [Book]
    var onSelect: (Book) -> Void
    var onOpen: (Book) -> Void
    var onImport: () -> Void

    private let columns = [GridItem(.adaptive(minimum: 104, maximum: 130), spacing: 14)]

    var body: some View {
        ScrollView {
            if books.isEmpty {
                empty
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                    ForEach(books, id: \.persistentModelID) { book in
                        CapsuleCard(book: book) { onSelect(book) }
                            .onTapGesture(count: 2) { onOpen(book) }
                    }
                }
                .padding(18)
            }
        }
        .background(SteamTheme.canvas)
    }

    private var empty: some View {
        VStack(spacing: 11) {
            Image(systemName: "books.vertical")
                .font(.system(size: 42))
                .foregroundStyle(SteamTheme.dim)
            Text("YOUR LIBRARY IS EMPTY")
                .font(.system(size: 13, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(Color(rgb: 0xDFE8EF))
            Text("Import PDFs or a whole folder, or drop files anywhere here.")
                .font(.system(size: 12))
                .foregroundStyle(SteamTheme.muted)

            Button(action: onImport) {
                Text("＋  ADD BOOKS")
                    .font(.system(size: 12.5, weight: .bold))
                    .tracking(0.4)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 9)
                    .background(SteamTheme.playGradient)
                    .clipShape(RoundedRectangle(cornerRadius: SteamTheme.radius))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, minHeight: 420)
    }
}
