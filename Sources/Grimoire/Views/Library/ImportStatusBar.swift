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
    let currentTitle: String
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
        .frame(height: 46)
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
                .background(
                    LinearGradient(
                        colors: [SteamTheme.selection, Color(rgb: 0x1B3348)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                )
                .clipShape(RoundedRectangle(cornerRadius: SteamTheme.radius))

            VStack(alignment: .leading, spacing: 2) {
                Text("Importing — \(currentTitle)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(rgb: 0xDFE8EF))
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
            parts.append("\(duplicatesSkipped) duplicate\(duplicatesSkipped == 1 ? "" : "s") skipped")
        }
        return parts.joined(separator: " · ")
    }

    private var idle: some View {
        HStack(spacing: 12) {
            Image(systemName: "books.vertical.fill")
                .font(.system(size: 12))
                .foregroundStyle(SteamTheme.dim)
            Text("\(libraryCount) book\(libraryCount == 1 ? "" : "s") in library")
                .font(.system(size: 11.5))
                .foregroundStyle(SteamTheme.muted)
            Spacer()
            Text(String(format: "%.1f hrs read", hoursRead))
                .font(.system(size: 11))
                .foregroundStyle(SteamTheme.dim)
        }
    }
}
