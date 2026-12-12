//
//  PlaylistsView.swift
//  Grimoire
//
//  Playlist shelves, Steam-style.
//

import SwiftUI
import SwiftData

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
                    ForEach(playlists, id: \.persistentModelID) { playlist in
                        SteamPanel(title: playlist.name, trailing: "\(playlist.books.count) books") {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 11) {
                                    ForEach(playlist.books, id: \.persistentModelID) { book in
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
