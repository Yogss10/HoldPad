// Draws HoldPad's icon. Run from this folder: swift draw.swift && iconutil -c icns HoldPad.iconset -o ../HoldPad.icns
import AppKit
import SwiftUI

struct Icon: View {
    private let glow = Color(red: 0.45, green: 0.95, blue: 0.9)

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.36, green: 0.36, blue: 0.95), Color(red: 0.10, green: 0.10, blue: 0.38)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.3), radius: 14, y: 10)
            pad
        }
        .frame(width: 1024, height: 1024)
    }

    private var pad: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 70, style: .continuous)
                .fill(.white.opacity(0.14))
                .overlay(RoundedRectangle(cornerRadius: 70, style: .continuous).strokeBorder(.white.opacity(0.55), lineWidth: 10))
            // Three buttons along the top
            HStack(spacing: 26) { ForEach(0..<3, id: \.self) { _ in Capsule().fill(.white.opacity(0.9)) } }
                .frame(width: 440, height: 40).offset(y: -160)
            // A slider on each edge, the right one in use
            level(0.4, .white.opacity(0.9)).offset(x: -242, y: 50)
            level(0.68, glow).offset(x: 242, y: 50)
            Circle().fill(.white).frame(width: 104, height: 104)
                .shadow(color: glow, radius: 40)
                .offset(x: 242, y: 50 + 140 - 280 * 0.68)
        }
        .frame(width: 640, height: 470)
    }

    private func level(_ amount: CGFloat, _ color: Color) -> some View {
        ZStack(alignment: .bottom) {
            Capsule().fill(.white.opacity(0.22))
            Capsule().fill(color).frame(height: 280 * amount)
        }
        .frame(width: 44, height: 280)
    }
}

@MainActor func write() throws {
    let folder = URL(fileURLWithPath: "HoldPad.iconset")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for points in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let renderer = ImageRenderer(content: Icon())
            renderer.scale = CGFloat(points * scale) / 1024
            let png = NSBitmapImageRep(cgImage: renderer.cgImage!).representation(using: .png, properties: [:])!
            try png.write(to: folder.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
        }
    }
}
try MainActor.assumeIsolated { try write() }
