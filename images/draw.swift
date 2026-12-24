// Draws the README's pictures from the app's own code. Nothing appears on screen. Run from the project folder:
//   d=$(mktemp -d) && cp Pad.swift Controller.swift System.swift "$d" && cp images/draw.swift "$d/main.swift" &&
//   sed -n '/^struct SettingsView/,/^}/p' main.swift | sed 's/height: 620/height: 745/; 1i\
//   import SwiftUI
//   ' > "$d/Settings.swift" &&
//   sed -i '' 's/private(set) var trusted = false/var trusted = true/' "$d/Controller.swift" &&
//   xcrun swiftc -swift-version 5 "$d"/*.swift -o "$d/draw" && "$d/draw" images
// The settings window is drawn taller than it opens, so that every setting shows without scrolling.
import AppKit
import SwiftUI

struct Diagram: View {
    private let height: CGFloat = 500
    private var width: CGFloat { height * PadEngine.aspect }
    private var edge: CGFloat { width * PadEngine.edge }
    private var top: CGFloat { height * (1 - PadEngine.top) }
    private let blue = Color(red: 0.30, green: 0.32, blue: 0.90), teal = Color(red: 0.0, green: 0.50, blue: 0.52)
    private let ink = Color(red: 0.12, green: 0.12, blue: 0.25)

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                button("backward.fill", "Skip back", "Tap, or hold to keep going")
                button("playpause.fill", "Play / pause", "Tap")
                button("forward.fill", "Skip forward", "Tap, or hold to keep going")
            }
            HStack(spacing: 0) {
                slider("sun.max.fill", "Brightness")
                VStack(spacing: 8) {
                    Image(systemName: "cursorarrow").font(.system(size: 34))
                    Text("Pointer").font(.system(size: 24, weight: .semibold))
                    Text("Moves and clicks as usual").font(.system(size: 17)).opacity(0.75)
                }
                .frame(width: width - 2 * edge, height: height - top)
                slider("speaker.wave.2.fill", "Volume")
            }
        }
        .foregroundStyle(ink)
        .background(.white, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(ink.opacity(0.35), lineWidth: 2) }
        .padding(36)
        .background(Color(red: 0.93, green: 0.94, blue: 0.98))
    }

    private func button(_ icon: String, _ title: String, _ how: String) -> some View {
        VStack(spacing: 3) {
            Label(title, systemImage: icon).font(.system(size: 21, weight: .semibold))
            Text(how).font(.system(size: 15))
        }
        .foregroundStyle(blue)
        .frame(width: width / CGFloat(PadEngine.buttons), height: top)
        .background { zone(blue) }
    }

    private func slider(_ icon: String, _ title: String) -> some View {
        VStack(spacing: 0) {
            Image(systemName: "chevron.up").font(.system(size: 22, weight: .bold))
            Spacer()
            Image(systemName: icon).font(.system(size: 24)).frame(height: 28)
            Text(title).font(.system(size: 21, weight: .semibold)).fixedSize().rotationEffect(.degrees(-90)).frame(width: edge, height: 130)
            Text("Slide").font(.system(size: 15))
            Spacer()
            Image(systemName: "chevron.down").font(.system(size: 22, weight: .bold))
        }
        .padding(.vertical, 22)
        .foregroundStyle(teal)
        .frame(width: edge, height: height - top)
        .background { zone(teal) }
    }

    private func zone(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous).fill(color.opacity(0.12)).padding(6)
    }
}

/// Never shown, but drawn as the window in front.
final class FrontWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}

@MainActor func save(_ image: NSBitmapImageRep, _ name: String) throws {
    try image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(name))
}

try MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.prohibited)
    NSApp.appearance = NSAppearance(named: .aqua)

    let renderer = ImageRenderer(content: Diagram().environment(\.colorScheme, .light))
    renderer.scale = 2
    try save(NSBitmapImageRep(cgImage: renderer.cgImage!), "trackpad.png")

    let window = FrontWindow(contentViewController: NSHostingController(rootView: SettingsView(pad: PadController(config: Config()))))
    window.title = "HoldPad"
    window.styleMask = [.titled, .closable]
    window.layoutIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(1))
    let frame = window.contentView!.superview!
    let size = frame.bounds.size
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8,
                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    image.size = size
    frame.cacheDisplay(in: frame.bounds, to: image)
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    // The sliders come out partly see-through, which shows on GitHub's dark pages.
    NSGraphicsContext.current!.compositingOperation = .destinationOver
    NSColor(white: 0.95, alpha: 1).setFill()
    NSBezierPath(rect: frame.bounds).fill()
    let corners = NSBezierPath(rect: frame.bounds)
    corners.append(NSBezierPath(roundedRect: frame.bounds, xRadius: 16, yRadius: 16))
    corners.windingRule = .evenOdd
    NSGraphicsContext.current!.compositingOperation = .clear
    corners.fill()
    NSGraphicsContext.current!.flushGraphics()
    try save(image, "settings.png")
}
