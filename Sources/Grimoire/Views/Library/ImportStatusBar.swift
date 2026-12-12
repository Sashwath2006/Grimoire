//
//  ImportStatusBar.swift
//  Grimoire
//
//  Steam's persistent bottom download bar, repurposed for PDF import progress.
//

import SwiftUI

struct ImportStatusBar: View {

    let isImporting: Bool
    let completed: Int
    let total: Int
    let duplicatesSkipped: Int
    let libraryCount: Int
    let hoursRead: Double

    var body: some View {
        HStack(spacing: 12) {
            if isImporting {
                importing
            } else {
                idle
            }
        }
        .padding(.horizontal, 16)
        .frame(height: SteamTheme.chromeHeight)
        .background(SteamTheme.chrome)
        .overlay(alignment: .top) {
            Rectangle().fill(.black).frame(height: 1)
        }
    }

    // MARK: States

    private var importing: some View {
        Group {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 14))
                .foregroundStyle(SteamTheme.accent)
                .frame(width: 28, height: 28)
                .background(SteamTheme.badgeGradient)
                .clipShape(RoundedRectangle(cornerRadius: SteamTheme.radius))

            VStack(alignment: .leading, spacing: 2) {
                Text("Importing books")
                    .font(.system(size: 11.5))
                    .foregroundStyle(SteamTheme.listText)
                    .lineLimit(1)
                Text(detailLine)
                    .font(.system(size: 10))
                    .foregroundStyle(SteamTheme.dim)
            }

            SteamProgressBar(
                fraction: total > 0 ? Double(completed) / Double(total) : 0,
                height: 4,
                tint: SteamTheme.playGradient
            )
            .frame(maxWidth: 300)

            Spacer()

            Text("\(max(0, total - completed)) remaining")
                .font(.system(size: 11))
                .foregroundStyle(SteamTheme.muted)
        }
    }

    private var detailLine: String {
        var parts = ["\(completed) of \(total)"]
        if duplicatesSkipped > 0 {
            parts.append("\(Format.plural(duplicatesSkipped, "duplicate")) skipped")
        }
        return parts.joined(separator: " · ")
    }

    private var idle: some View {
        HStack(spacing: 12) {
            Image(systemName: "books.vertical.fill")
                .font(.system(size: 12))
                .foregroundStyle(SteamTheme.dim)
            Text("\(Format.plural(libraryCount, "book")) in library")
                .font(.system(size: 11.5))
                .foregroundStyle(SteamTheme.muted)
            Spacer()
            Text("\(Format.hours(hoursRead * 3600)) hrs read")
                .font(.system(size: 11))
                .foregroundStyle(SteamTheme.dim)
        }
    }
}
