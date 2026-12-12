//
//  SteamTheme.swift
//  Grimoire
//
//  Steam-client palette and shared chrome. Deliberately NOT semantic system
//  colours: this skin ignores the host appearance the way Steam, Discord and
//  Spotify do, so the window looks identical in Light and Dark mode.
//

import SwiftUI

extension Color {
    init(rgb: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255,
            opacity: opacity
        )
    }
}

enum SteamTheme {

    // Surfaces
    static let canvas = Color(rgb: 0x1B2838)
    static let chrome = Color(rgb: 0x171A21)
    static let panel = Color(rgb: 0x16202D)
    static let raised = Color(rgb: 0x1F2D3A)
    static let selection = Color(rgb: 0x2A475E)

    // Text
    static let text = Color(rgb: 0xC7D5E0)
    static let bright = Color(rgb: 0xFFFFFF)
    static let muted = Color(rgb: 0x8F98A0)
    static let dim = Color(rgb: 0x5F6D79)

    // Accents
    static let accent = Color(rgb: 0x66C0F4)
    static let accentDeep = Color(rgb: 0x417A9B)
    static let warning = Color(rgb: 0xE8A33D)

    static let playGradient = LinearGradient(
        colors: [Color(rgb: 0xA4D007), Color(rgb: 0x536904)],
        startPoint: .top,
        endPoint: .bottom
    )

    static let accentGradient = LinearGradient(
        colors: [accentDeep, accent],
        startPoint: .leading,
        endPoint: .trailing
    )

    /// Steam uses hard 3pt corners, not macOS's soft 10pt ones.
    static let radius: CGFloat = 3

    /// Deterministic cover art colours for books with no embedded thumbnail.
    static func placeholderGradient(for seed: String) -> LinearGradient {
        let palettes: [(UInt32, UInt32)] = [
            (0x2B1B3D, 0x6B2D5C), (0x4A1010, 0xA32E2E), (0x13405C, 0x2E7FA8),
            (0x1F4A42, 0x3E8C7A), (0x5C4A1F, 0x9B8445), (0x1B2E5C, 0x4A6FB5),
            (0x7A1F3D, 0xC9455E), (0x3A3A3C, 0x636366)
        ]
        let index = abs(seed.hashValue) % palettes.count
        let pair = palettes[index]
        return LinearGradient(
            colors: [Color(rgb: pair.0), Color(rgb: pair.1)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

// MARK: - Shared chrome pieces

/// Uppercase tracked section label used throughout the Steam client.
struct SteamSectionLabel: View {
    let text: String
    var trailing: String?

    var body: some View {
        HStack(spacing: 6) {
            Text(text.uppercased())
                .font(.system(size: 10.5, weight: .bold))
                .tracking(0.9)
                .foregroundStyle(SteamTheme.dim)
            Spacer(minLength: 4)
            if let trailing {
                Text(trailing)
                    .font(.system(size: 10))
                    .foregroundStyle(SteamTheme.dim.opacity(0.8))
            }
        }
    }
}

/// Bordered dark panel with an accent-coloured header.
struct SteamPanel<Content: View>: View {
    let title: String
    var trailing: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title.uppercased())
                    .font(.system(size: 11, weight: .bold))
                    .tracking(0.7)
                    .foregroundStyle(SteamTheme.accent)
                Spacer()
                if let trailing {
                    Text(trailing)
                        .font(.system(size: 10))
                        .foregroundStyle(SteamTheme.dim)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(SteamTheme.panel)
            .overlay(alignment: .bottom) {
                Rectangle().fill(.black.opacity(0.45)).frame(height: 1)
            }

            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(SteamTheme.panel)
        .clipShape(RoundedRectangle(cornerRadius: SteamTheme.radius))
        .overlay(
            RoundedRectangle(cornerRadius: SteamTheme.radius)
                .strokeBorder(.black.opacity(0.4), lineWidth: 1)
        )
    }
}

/// Thin progress track in Steam blue.
struct SteamProgressBar: View {
    let fraction: Double
    var height: CGFloat = 4
    var tint: LinearGradient = SteamTheme.accentGradient

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(rgb: 0x0D151C))
                Capsule()
                    .fill(tint)
                    .frame(width: max(0, min(1, fraction)) * geo.size.width)
            }
        }
        .frame(height: height)
    }
}

/// Book cover with graceful fallback to a deterministic gradient.
struct CoverArt: View {
    let data: Data?
    let title: String
    var corner: CGFloat = SteamTheme.radius

    var body: some View {
        Group {
            if let data, let image = NSImage(data: data) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack(alignment: .bottomLeading) {
                    Rectangle().fill(SteamTheme.placeholderGradient(for: title))
                    Text(title)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(3)
                        .padding(8)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: corner))
        .overlay(
            RoundedRectangle(cornerRadius: corner)
                .strokeBorder(.black.opacity(0.5), lineWidth: 1)
        )
    }
}
