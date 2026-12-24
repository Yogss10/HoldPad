import AppKit
import Combine
import SwiftUI

/// The short notification shown when the pad turns on or off.
struct NoticeView: View {
    let isOn: Bool
    let shortcut: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isOn ? "hand.point.up.left.fill" : "hand.point.up.left")
                .font(.title2).foregroundStyle(isOn ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(isOn ? "Trackpad controls are on" : "Trackpad controls are off").font(.headline)
                Text("\(shortcut) turns them \(isOn ? "off" : "on")").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .fixedSize()
    }
}

/// Shown in the same place while an edge is changing the volume or brightness.
struct LevelView: View {
    let action: SliderAction
    let level: Float

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: action == .volume ? (level > 0 ? "speaker.wave.2.fill" : "speaker.slash.fill") : "sun.max.fill")
                .font(.title2).foregroundStyle(Color.accentColor).frame(width: 28)
            VStack(spacing: 6) {
                HStack {
                    Text(action.rawValue)
                    Spacer()
                    Text("\(Int((level * 100).rounded()))%").monospacedDigit()
                }
                .font(.headline)
                Capsule().fill(.secondary.opacity(0.3)).frame(height: 6)
                    .overlay(alignment: .leading) { Capsule().fill(Color.accentColor).frame(width: 170 * CGFloat(level)) }
            }
            .frame(width: 170)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .fixedSize()
    }
}

struct SettingsView: View {
    @ObservedObject var pad: PadController

    var body: some View {
        Form {
            if !pad.trusted {
                Section {
                    Text("HoldPad needs the Accessibility permission to hold the pointer still and press keys for you. It never looks at what you type.")
                    Button("Allow in System Settings…") { pad.askForPermission() }
                }
            }
            if pad.reader == nil {
                Section { Text("This version of macOS doesn't let HoldPad read the trackpad.").foregroundStyle(.red) }
            }
            Section("Turn on and off") {
                picker("Shortcut", $pad.config.shortcut)
                if pad.shortcutTaken { Text("Another app is using this shortcut. Choose a different one.").foregroundStyle(.red) }
            }
            Section("Slide an edge") {
                picker("Left", $pad.config.left)
                speed("Left speed", $pad.config.leftSpeed)
                picker("Right", $pad.config.right)
                speed("Right speed", $pad.config.rightSpeed)
            }
            Section("Tap the top") {
                picker("Left", $pad.config.buttons[0])
                picker("Middle", $pad.config.buttons[1])
                picker("Right", $pad.config.buttons[2])
            }
            Section("Draw in the middle") {
                Toggle(isOn: $pad.config.drawShapes) {
                    Text("Draw shapes")
                    Text("While the trackpad controls are on, one finger draws instead of moving the pointer.")
                }
                ForEach(pad.config.drawShapes ? Shape.allCases : [], id: \.self) { shape in
                    picker(shape.rawValue, Binding(get: { pad.config.shapes[shape.rawValue] ?? .nothing },
                                                   set: { pad.config.shapes[shape.rawValue] = $0 }))
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 400, height: 620)
    }

    private func speed(_ title: String, _ value: Binding<Double>) -> some View {
        LabeledContent(title) {
            HStack {
                Slider(value: value, in: Config.speeds, step: 0.25) { Text(title) } minimumValueLabel: { Text("Slow") } maximumValueLabel: { Text("Fast") }
                    .labelsHidden()
                Text("\(value.wrappedValue.formatted())×").monospacedDigit().frame(width: 44, alignment: .trailing)
            }
            .font(.callout)
        }
    }

    private func picker<T: CaseIterable & Hashable & RawRepresentable>(_ title: String, _ value: Binding<T>) -> some View
    where T.RawValue == String, T.AllCases: RandomAccessCollection {
        Picker(title, selection: value) { ForEach(T.allCases, id: \.self) { Text($0.rawValue) } }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let pad = PadController()
    private var notice: NSPanel!
    private var settings: NSWindow!
    private var statusItem: NSStatusItem!
    private var toggleItem: NSMenuItem!
    private var subscription: AnyCancellable?
    private var hideNotice: DispatchWorkItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        notice = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        notice.level = .statusBar
        notice.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        notice.isOpaque = false
        notice.backgroundColor = .clear
        notice.ignoresMouseEvents = true
        notice.hidesOnDeactivate = false

        settings = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(pad: pad)))
        settings.title = "HoldPad"
        settings.styleMask = [.titled, .closable]
        settings.isReleasedWhenClosed = false

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        toggleItem = menu.addItem(withTitle: "", action: #selector(toggle), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Quit HoldPad", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu

        showState(false)
        subscription = pad.$isOn.dropFirst().sink { [weak self] in self?.showState($0); self?.showNotice($0) }
        pad.onLevel = { [weak self] in self?.show(LevelView(action: $0, level: $1), for: 1) }
        pad.start()
        if !pad.trusted { showSettings() }
    }

    func applicationWillTerminate(_ notification: Notification) { pad.turn(on: false) }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { showSettings(); return false }

    @objc private func toggle() { pad.toggle() }

    @objc private func showSettings() {
        if !settings.isVisible { settings.layoutIfNeeded(); settings.center() }
        settings.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showState(_ on: Bool) {
        statusItem.button?.image = NSImage(systemSymbolName: on ? "hand.point.up.left.fill" : "hand.point.up.left",
                                           accessibilityDescription: on ? "HoldPad, on" : "HoldPad, off")
        toggleItem.title = on ? "Turn Off" : "Turn On"
    }

    private func showNotice(_ on: Bool) {
        show(NoticeView(isOn: on, shortcut: pad.config.shortcut.rawValue), for: 2)
    }

    /// Top right, like a macOS notification.
    private func show<Content: View>(_ content: Content, for seconds: Double) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        let view = notice.contentView as? NSHostingView<Content> ?? NSHostingView(rootView: content)
        view.rootView = content
        let size = view.fittingSize, area = screen.visibleFrame
        if notice.contentView !== view { notice.contentView = view }
        notice.setFrame(NSRect(x: area.maxX - size.width - 16, y: area.maxY - size.height - 16, width: size.width, height: size.height), display: true)
        notice.orderFrontRegardless()
        hideNotice?.cancel()
        let hide = DispatchWorkItem { [weak self] in self?.notice.orderOut(nil) }
        hideNotice = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: hide)
    }
}

// Top-level code already runs on the main thread; this tells the compiler so.
try MainActor.assumeIsolated {
    let app = NSApplication.shared
    let arguments = CommandLine.arguments
    if arguments.count == 3, arguments[1] == "--check" {
        try selfCheck(preview: arguments[2])
    } else {
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() } // NSApplication holds its delegate weakly
    }
}
