//
//  GrimoireApp.swift
//  Grimoire
//
//  App entry point — configures the SwiftData container for all five models.
//

import SwiftUI
import SwiftData
import AppKit

@main
struct GrimoireApp: App {

    /// Every persisted model in the app.
    static let schemaModels: [any PersistentModel.Type] = [
        Book.self,
        Bookmark.self,
        ReadingSession.self,
        Playlist.self,
        ReadingGoal.self,
        Achievement.self,
        ActivityEvent.self
    ]

    init() {
        // Make sure Application Support/Grimoire/Books exists before any import.
        PDFImportService.prepareStorage()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 1000, minHeight: 680)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 1280, height: 860)
        .windowToolbarStyle(.unified)
        .modelContainer(
            for: [
                Book.self,
                Bookmark.self,
                ReadingSession.self,
                Playlist.self,
                ReadingGoal.self,
                Achievement.self,
                ActivityEvent.self
            ],
            isUndoEnabled: true
        )
        .commands {
            CommandGroup(replacing: .newItem) { }
            SidebarCommands()
        }
    }
}
