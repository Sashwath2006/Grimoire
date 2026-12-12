//
//  ReadingTracker.swift
//  Grimoire
//
//  Tracks *active* reading time for the open book: ticks once per second,
//  auto-pauses when the app loses focus or the reader goes idle for 60s,
//  and persists a ReadingSession on close / background.
//

import Foundation
import Combine
import AppKit
import SwiftData

@MainActor
final class ReadingTracker: ObservableObject {

    // MARK: Tunables

    /// Seconds of no scroll / page-turn / mouse activity before auto-pausing.
    static let idleThreshold: TimeInterval = 60

    /// Sessions shorter than this are discarded as noise.
    static let minimumPersistableSeconds: TimeInterval = 15

    // MARK: Published State

    @Published private(set) var elapsedSeconds: TimeInterval = 0
    @Published private(set) var pagesTurnedInSession: Int = 0
    @Published private(set) var isPausedForIdle: Bool = false
    @Published private(set) var isRunning: Bool = false

    // MARK: Private State

    private var timer: Timer?
    private var sessionStart: Date = .now
    private var lastActivity: Date = .now
    private weak var book: Book?

    // MARK: Formatting

    /// `MM:SS` (or `H:MM:SS` past an hour) for the toolbar timer pill.
    var formattedElapsed: String {
        let total = Int(elapsedSeconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    // MARK: Lifecycle

    func start(book: Book) {
        stopTimer()

        self.book = book
        elapsedSeconds = 0
        pagesTurnedInSession = 0
        isPausedForIdle = false
        isRunning = true
        sessionStart = .now
        lastActivity = .now

        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Call on every scroll, page turn, key press or mouse move in the reader.
    func registerActivity() {
        lastActivity = .now
        if isPausedForIdle && NSApplication.shared.isActive {
            isPausedForIdle = false
        }
    }

    func registerPageTurn() {
        pagesTurnedInSession += 1
        registerActivity()
    }

    // MARK: Ticking

    private func tick() {
        guard isRunning else { return }

        let appActive = NSApplication.shared.isActive
        let idle = Date().timeIntervalSince(lastActivity) >= Self.idleThreshold

        let shouldPause = !appActive || idle
        if shouldPause != isPausedForIdle {
            isPausedForIdle = shouldPause
        }

        guard !shouldPause else { return }
        elapsedSeconds += 1
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: Persistence

    /// Stops tracking and writes a `ReadingSession` when the session is long enough.
    @discardableResult
    func stopAndSave(context: ModelContext) -> ReadingSession? {
        stopTimer()
        isRunning = false

        defer {
            elapsedSeconds = 0
            pagesTurnedInSession = 0
            isPausedForIdle = false
            book = nil
        }

        guard
            let book,
            elapsedSeconds >= Self.minimumPersistableSeconds
        else { return nil }

        let session = ReadingSession(
            startTime: sessionStart,
            durationSeconds: elapsedSeconds,
            pagesTurned: pagesTurnedInSession,
            book: book
        )

        context.insert(session)

        // If the write fails the session is gone — don't hand the caller a
        // model it will log activity and achievements against.
        guard context.saveChanges() else {
            context.delete(session)
            return nil
        }
        return session
    }

    deinit {
        timer?.invalidate()
    }
}
