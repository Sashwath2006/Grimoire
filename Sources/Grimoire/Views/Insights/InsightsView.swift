//
//  InsightsView.swift
//  Grimoire
//
//  Library-wide stats and the full milestone list.
//

import SwiftUI
import SwiftData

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
                    SteamStatTile(value: "\(stats.totalBooks)", label: "Books", valueSize: 20)
                    SteamStatTile(value: "\(stats.finishedBooks)", label: "Finished", valueSize: 20)
                    SteamStatTile(value: Format.hours(stats.totalSecondsRead), label: "Hours Read", valueSize: 20)
                    SteamStatTile(value: "\(stats.sessionCount)", label: "Sessions", valueSize: 20)
                    SteamStatTile(value: "\(stats.streakDays)", label: "Day Streak", valueSize: 20)
                    SteamStatTile(
                        value: String(format: "%.0f", stats.averageSessionMinutes),
                        unit: "min", label: "Avg Session", valueSize: 20
                    )
                }
                .background(SteamTheme.panel)
                .overlay(alignment: .bottom) { Rectangle().fill(.black).frame(height: 1) }

                SteamPanel(
                    title: "All Milestones",
                    trailing: "\(achievements.filter(\.isUnlocked).count) of \(AchievementEngine.definitions.count)"
                ) {
                    VStack(spacing: 0) {
                        ForEach(AchievementEngine.ordered(achievements)) { item in
                            HStack(spacing: 11) {
                                Image(systemName: item.symbolName)
                                    .font(.system(size: 15))
                                    .foregroundStyle(item.isUnlocked ? SteamTheme.accent : SteamTheme.dim)
                                    .frame(width: 36, height: 36)
                                    .background(item.isUnlocked ? SteamTheme.selection : SteamTheme.badgeLocked)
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
                                Rectangle().fill(SteamTheme.hairline).frame(height: 1)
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

    /// Single source of truth shared with the achievement engine, so the
    /// header can never disagree with the badges.
    private var stats: LibraryStats {
        var computed = LibraryStats()
        computed.totalBooks = books.count
        computed.finishedBooks = books.filter { $0.status == .finished }.count
        computed.sessionCount = sessions.count
        computed.totalSecondsRead = sessions.reduce(0) { $0 + $1.durationSeconds }
        computed.streakDays = AchievementEngine.currentStreak(from: sessions, calendar: .current)
        return computed
    }

}
