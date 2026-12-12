//
//  PlaylistCreationSheet.swift
//  Grimoire
//
//  Name + SF Symbol picker for a new playlist.
//

import SwiftUI
import SwiftData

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
