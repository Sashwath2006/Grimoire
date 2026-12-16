//
//  PaperTextureService.swift
//  Grimoire
//
//  Procedurally generates a handful of paper-grain textures — fiber noise,
//  weave, halftone dots, foxing — purely with CoreGraphics. No image assets
//  are shipped; everything here is drawn, the same philosophy as
//  Scripts/make-icon.swift uses for the app icon.
//
//  Inspired by the standalone macOS app "Deckle" (github.com/Kelvanic/deckle),
//  which overlays a paper-grain texture on the whole screen. This is scoped
//  to the reader's page canvas instead — system-wide screen overlays are a
//  different, much more invasive feature than a PDF reader should reach for.
//

import AppKit
import CoreGraphics

enum PaperTexturePackage: String, CaseIterable, Identifiable, Sendable {
    case none
    case cotton
    case linen
    case kraft
    case newsprint
    case vintage

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "None"
        case .cotton: return "Cotton"
        case .linen: return "Linen"
        case .kraft: return "Kraft"
        case .newsprint: return "Newsprint"
        case .vintage: return "Vintage"
        }
    }

    /// How the texture layer blends with the page beneath it. Core Image
    /// compositing-filter names, usable directly as a `CALayer.compositingFilter`
    /// value. A straight alpha composite (normalBlendMode) is what actually
    /// shows the grain — softLight/multiply looked good in isolation but
    /// nearly disappeared once composited over the reader's near-white page.
    var blendMode: String {
        "normalBlendMode"
    }
}

/// A tiny deterministic PRNG so the same package always draws the same
/// grain — otherwise it would visibly swim every time the layer resizes.
private struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }

    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }

    mutating func double() -> Double { Double(next() % 1_000_000) / 1_000_000 }
    mutating func double(_ range: ClosedRange<Double>) -> Double {
        range.lowerBound + double() * (range.upperBound - range.lowerBound)
    }
}

@MainActor
enum PaperTextureService {

    /// Cached by package + size rounded to the nearest 64pt, so a window
    /// resize doesn't regenerate on every pixel of drag.
    private static var cache: [String: CGImage] = [:]

    static func texture(for package: PaperTexturePackage, size: CGSize) -> CGImage? {
        guard package != .none, size.width > 1, size.height > 1 else { return nil }

        let roundedW = max(64, (size.width / 64).rounded(.up) * 64)
        let roundedH = max(64, (size.height / 64).rounded(.up) * 64)
        let key = "\(package.rawValue)-\(Int(roundedW))x\(Int(roundedH))"

        if let cached = cache[key] { return cached }
        let image = render(package: package, size: CGSize(width: roundedW, height: roundedH))
        cache[key] = image
        return image
    }

    // MARK: - Rendering

    private static func render(package: PaperTexturePackage, size: CGSize) -> CGImage? {
        let scale: CGFloat = 1 // texture detail doesn't need Retina density
        let width = Int(size.width * scale)
        let height = Int(size.height * scale)

        guard let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        var rng = SeededRandom(seed: UInt64(package.rawValue.hashValue.magnitude))
        let bounds = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))

        switch package {
        case .none: return nil
        case .cotton: drawFiberNoise(ctx, bounds, &rng, perThousandSqPt: 55, tint: (1, 1, 1), strength: 0.10)
        case .linen: drawWeave(ctx, bounds, &rng)
        case .kraft: drawFiberNoise(ctx, bounds, &rng, perThousandSqPt: 75, tint: (0.55, 0.42, 0.28), strength: 0.16)
        case .newsprint: drawHalftone(ctx, bounds, &rng)
        case .vintage: drawVintage(ctx, bounds, &rng)
        }

        guard let image = ctx.makeImage() else { return nil }
        return image
    }

    /// Converts a "strokes per 1000 square points" rate into an actual
    /// count for this canvas — fixed stroke counts looked fine in a small
    /// swatch and were nearly invisible once stretched over a full page.
    /// Clamped so a very large window doesn't render tens of thousands of
    /// strokes.
    private static func strokeCount(for bounds: CGRect, perThousandSqPt: Double) -> Int {
        let area = Double(bounds.width * bounds.height)
        return max(300, min(30_000, Int(area / 1000 * perThousandSqPt)))
    }

    /// Short, randomly rotated hairline strokes at varying opacity — the
    /// base look shared by Cotton and Kraft, differing only in tint/density.
    private static func drawFiberNoise(
        _ ctx: CGContext, _ bounds: CGRect, _ rng: inout SeededRandom,
        perThousandSqPt: Double, tint: (CGFloat, CGFloat, CGFloat), strength: CGFloat
    ) {
        for _ in 0..<strokeCount(for: bounds, perThousandSqPt: perThousandSqPt) {
            let x = rng.double(0...Double(bounds.width))
            let y = rng.double(0...Double(bounds.height))
            let length = rng.double(2...9)
            let angle = rng.double(0...(2 * .pi))
            let alpha = strength * rng.double(0.3...1.0)
            let lighten = rng.next() % 2 == 0

            ctx.setStrokeColor(
                red: tint.0 * (lighten ? 1.0 : 0.3),
                green: tint.1 * (lighten ? 1.0 : 0.3),
                blue: tint.2 * (lighten ? 1.0 : 0.3),
                alpha: alpha
            )
            ctx.setLineWidth(0.6)
            ctx.move(to: CGPoint(x: x, y: y))
            ctx.addLine(to: CGPoint(x: x + CGFloat(cos(angle)) * length, y: y + CGFloat(sin(angle)) * length))
            ctx.strokePath()
        }
    }

    /// Two perpendicular sets of evenly spaced hairlines, like a woven cloth.
    private static func drawWeave(_ ctx: CGContext, _ bounds: CGRect, _ rng: inout SeededRandom) {
        drawFiberNoise(ctx, bounds, &rng, perThousandSqPt: 35, tint: (1, 1, 1), strength: 0.08)

        let spacing: CGFloat = 5
        ctx.setLineWidth(0.5)
        var x: CGFloat = 0
        while x < bounds.width {
            let jitter = CGFloat(rng.double(-0.6...0.6))
            ctx.setStrokeColor(red: 0, green: 0, blue: 0, alpha: 0.05 + rng.double(0...0.035))
            ctx.move(to: CGPoint(x: x + jitter, y: 0))
            ctx.addLine(to: CGPoint(x: x + jitter, y: bounds.height))
            ctx.strokePath()
            x += spacing
        }
        var y: CGFloat = 0
        while y < bounds.height {
            let jitter = CGFloat(rng.double(-0.6...0.6))
            ctx.setStrokeColor(red: 0, green: 0, blue: 0, alpha: 0.04 + rng.double(0...0.035))
            ctx.move(to: CGPoint(x: 0, y: y + jitter))
            ctx.addLine(to: CGPoint(x: bounds.width, y: y + jitter))
            ctx.strokePath()
            y += spacing
        }
    }

    /// A faint dot grid, like halftone-printed newsprint.
    private static func drawHalftone(_ ctx: CGContext, _ bounds: CGRect, _ rng: inout SeededRandom) {
        ctx.setFillColor(red: 0.90, green: 0.89, blue: 0.84, alpha: 1)
        ctx.fill(bounds)
        drawFiberNoise(ctx, bounds, &rng, perThousandSqPt: 40, tint: (0.3, 0.3, 0.28), strength: 0.10)

        let spacing: CGFloat = 4
        var y: CGFloat = 0
        while y < bounds.height {
            var x: CGFloat = 0
            while x < bounds.width {
                let r = CGFloat(rng.double(0.3...0.9))
                ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 0.09 * r)
                ctx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
                x += spacing
            }
            y += spacing
        }
    }

    /// Aged, yellowed base with soft foxing blotches.
    private static func drawVintage(_ ctx: CGContext, _ bounds: CGRect, _ rng: inout SeededRandom) {
        ctx.setFillColor(red: 0.72, green: 0.62, blue: 0.42, alpha: 0.12)
        ctx.fill(bounds)
        drawFiberNoise(ctx, bounds, &rng, perThousandSqPt: 65, tint: (0.5, 0.4, 0.25), strength: 0.14)

        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return }
        let blotchCount = max(6, min(400, Int(bounds.width * bounds.height / 12_000)))
        for _ in 0..<blotchCount {
            let cx = rng.double(0...Double(bounds.width))
            let cy = rng.double(0...Double(bounds.height))
            let radius = rng.double(18...60)
            let alpha = rng.double(0.05...0.16)

            guard let gradient = CGGradient(
                colorsSpace: space,
                colors: [
                    CGColor(red: 0.45, green: 0.32, blue: 0.14, alpha: alpha),
                    CGColor(red: 0.45, green: 0.32, blue: 0.14, alpha: 0)
                ] as CFArray,
                locations: [0, 1]
            ) else { continue }

            ctx.drawRadialGradient(
                gradient,
                startCenter: CGPoint(x: cx, y: cy), startRadius: 0,
                endCenter: CGPoint(x: cx, y: cy), endRadius: radius,
                options: []
            )
        }
    }
}
