//
//  make-icon.swift
//  Generates AppIcon.png (1024×1024) using CoreGraphics only — no assets,
//  no Photoshop, no third-party tooling.
//

import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let out = URL(fileURLWithPath: CommandLine.arguments[1])

guard let ctx = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else { exit(1) }

func color(_ rgb: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((rgb >> 16) & 0xFF)/255,
            green: CGFloat((rgb >> 8) & 0xFF)/255,
            blue: CGFloat(rgb & 0xFF)/255, alpha: a)
}

let S = CGFloat(size)

// Rounded-rect background with the Steam navy gradient.
let radius: CGFloat = S * 0.2237   // macOS squircle approximation
let bg = CGPath(roundedRect: CGRect(x: 0, y: 0, width: S, height: S),
                cornerWidth: radius, cornerHeight: radius, transform: nil)
ctx.saveGState()
ctx.addPath(bg)
ctx.clip()

let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                      colors: [color(0x2A475E), color(0x171A21)] as CFArray,
                      locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: S), end: CGPoint(x: S, y: 0), options: [])

// Subtle top sheen.
let sheen = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                       colors: [color(0x66C0F4, 0.18), color(0x66C0F4, 0)] as CFArray,
                       locations: [0, 1])!
ctx.drawLinearGradient(sheen, start: CGPoint(x: 0, y: S), end: CGPoint(x: 0, y: S * 0.45), options: [])

// --- Book: three stacked pages with a blue spine ---
let bookW = S * 0.50, bookH = S * 0.56
let bx = (S - bookW) / 2, by = (S - bookH) / 2 - S * 0.015

// Back pages, offset for depth.
for (i, inset) in [(0, CGFloat(0.055)), (1, CGFloat(0.028))] {
    let shade = i == 0 ? 0.45 : 0.68
    ctx.setFillColor(CGColor(red: 0.78*shade+0.14, green: 0.84*shade+0.14, blue: 0.88*shade+0.14, alpha: 1))
    let r = CGRect(x: bx + S*inset, y: by + S*inset*0.5,
                   width: bookW - S*inset*2, height: bookH - S*inset)
    ctx.addPath(CGPath(roundedRect: r, cornerWidth: S*0.02, cornerHeight: S*0.02, transform: nil))
    ctx.fillPath()
}

// Front page.
ctx.setFillColor(color(0xF2F6F9))
ctx.addPath(CGPath(roundedRect: CGRect(x: bx, y: by, width: bookW, height: bookH),
                   cornerWidth: S*0.025, cornerHeight: S*0.025, transform: nil))
ctx.fillPath()

// Spine.
ctx.setFillColor(color(0x66C0F4))
ctx.addPath(CGPath(roundedRect: CGRect(x: bx, y: by, width: S*0.072, height: bookH),
                   cornerWidth: S*0.025, cornerHeight: S*0.025, transform: nil))
ctx.fillPath()
ctx.setFillColor(color(0x66C0F4))
ctx.fill(CGRect(x: bx + S*0.045, y: by, width: S*0.03, height: bookH))

// Text lines on the page.
ctx.setFillColor(color(0x8F98A0, 0.55))
let lineX = bx + S*0.115
var lineY = by + bookH - S*0.10
let widths: [CGFloat] = [0.30, 0.26, 0.30, 0.22, 0.29, 0.25, 0.18]
for w in widths {
    ctx.addPath(CGPath(roundedRect: CGRect(x: lineX, y: lineY, width: S*w, height: S*0.019),
                       cornerWidth: S*0.009, cornerHeight: S*0.009, transform: nil))
    ctx.fillPath()
    lineY -= S*0.065
}

// Progress bar across the lower page — the app's signature element.
ctx.setFillColor(color(0x0D151C, 0.18))
ctx.addPath(CGPath(roundedRect: CGRect(x: lineX, y: by + S*0.055, width: S*0.30, height: S*0.026),
                   cornerWidth: S*0.013, cornerHeight: S*0.013, transform: nil))
ctx.fillPath()
ctx.setFillColor(color(0xA4D007))
ctx.addPath(CGPath(roundedRect: CGRect(x: lineX, y: by + S*0.055, width: S*0.30*0.62, height: S*0.026),
                   cornerWidth: S*0.013, cornerHeight: S*0.013, transform: nil))
ctx.fillPath()

ctx.restoreGState()

guard let image = ctx.makeImage(),
      let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil)
else { exit(2) }
CGImageDestinationAddImage(dest, image, nil)
guard CGImageDestinationFinalize(dest) else { exit(3) }
print("wrote \(out.path)")
