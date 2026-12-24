import AppKit
import Carbon.HIToolbox
import SwiftUI

/// The keyboard shortcuts that can turn the pad on and off.
enum Shortcut: String, CaseIterable, Codable {
    case t = "⌃⌥T", p = "⌃⌥P", space = "⌃⌥Space", commandT = "⌃⌥⌘T"

    var key: Int {
        switch self {
        case .t, .commandT: kVK_ANSI_T
        case .p: kVK_ANSI_P
        case .space: kVK_Space
        }
    }
    var modifiers: Int { controlKey | optionKey | (self == .commandT ? cmdKey : 0) }
}

struct Config: Codable, Equatable {
    var shortcut = Shortcut.t
    var drawShapes = false
    var showLayout = false
    var skipSeconds = 5 // what one skip does in the video player; only used to show the total
    var left = SliderAction.brightness
    var right = SliderAction.volume
    var leftSpeed = 1.0
    var rightSpeed = 1.0
    var buttons: [Action] = [.skipBack, .playPause, .skipForward]
    var shapes: [String: Action] = [
        Shape.circle.rawValue: .missionControl, Shape.tick.rawValue: .copy, Shape.z.rawValue: .undo,
        Shape.up.rawValue: .newTab, Shape.down.rawValue: .spotlight,
    ]

    static let speeds = 0.25...3.0

    init() {}

    /// How far a slide goes: at normal speed, the whole edge below the buttons is 1.
    func travel(_ side: Side, _ amount: CGFloat) -> CGFloat {
        amount / PadEngine.top * (side == .left ? leftSpeed : rightSpeed)
    }

    /// Settings saved by an earlier version keep what they have and get defaults for the rest.
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        shortcut = try saved.decodeIfPresent(Shortcut.self, forKey: .shortcut) ?? shortcut
        drawShapes = try saved.decodeIfPresent(Bool.self, forKey: .drawShapes) ?? drawShapes
        showLayout = try saved.decodeIfPresent(Bool.self, forKey: .showLayout) ?? showLayout
        skipSeconds = min(30, max(5, try saved.decodeIfPresent(Int.self, forKey: .skipSeconds) ?? skipSeconds))
        left = try saved.decodeIfPresent(SliderAction.self, forKey: .left) ?? left
        right = try saved.decodeIfPresent(SliderAction.self, forKey: .right) ?? right
        func speed(_ key: CodingKeys) throws -> Double {
            min(Self.speeds.upperBound, max(Self.speeds.lowerBound, try saved.decodeIfPresent(Double.self, forKey: key) ?? 1))
        }
        leftSpeed = try speed(.leftSpeed)
        rightSpeed = try speed(.rightSpeed)
        if let list = try saved.decodeIfPresent([Action].self, forKey: .buttons), list.count == PadEngine.buttons { buttons = list }
        shapes = try saved.decodeIfPresent([String: Action].self, forKey: .shapes) ?? shapes
    }

    static func load() -> Config {
        UserDefaults.standard.data(forKey: "config").flatMap { try? JSONDecoder().decode(Config.self, from: $0) } ?? Config()
    }

    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: "config") }
}

/// Where the fingers are, for the layout picture. Separate from PadController so that a moving finger
/// doesn't redraw Settings.
@MainActor
final class Fingers: ObservableObject {
    @Published var touches: [Touch] = []
}

@MainActor
final class PadController: ObservableObject {
    @Published var config: Config {
        didSet {
            config.save()
            if config.shortcut != oldValue.shortcut { registerShortcut() }
        }
    }
    @Published private(set) var trusted = false
    @Published private(set) var isOn = false
    @Published private(set) var shortcutTaken = false

    /// Called during a slide with the new level, 0...1.
    var onLevel: ((SliderAction, Float) -> Void)?

    /// Called after each skip with the seconds skipped so far by this touch, negative for back.
    var onSkip: ((Int) -> Void)?
    var run: (Action) -> Void = { $0.run() } // replaced in the self-check, which presses no keys

    let fingers = Fingers()
    let reader = TouchReader()
    private(set) var engine = PadEngine()
    private var hotKey: HotKey?
    private var tap: CFMachPort?
    private var permissionTimer: Timer?
    private var sliderRemainder: CGFloat = 0
    private var anchor: CGPoint? // where the pointer is held while the pad has the touch
    private var swallowedPress = false
    private var holdTimer: Timer?
    private var skips = 0 // by the touch that is down
    private var ignoreClicksUntil = Date.distantPast // tap-to-click arrives just after the finger lifts
    private var lastTyped = Date.distantPast

    init(config: Config = .load()) { self.config = config }

    func start() {
        HotKey.onPress = { [weak self] in self?.toggle() }
        registerShortcut()
        // Trackpads stop reporting after sleep until they are started again.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self, self.isOn { self.turn(on: true) } }
        }
        connect()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.connect() }
        }
    }

    func askForPermission() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    /// Without the permission this only asks for it, since the pad couldn't hold the pointer still.
    func toggle() {
        if trusted { turn(on: !isOn) } else { askForPermission() }
    }

    func turn(on: Bool) {
        letGo()
        engine = PadEngine()
        fingers.touches = []
        TouchReader.onTouches = { [weak self] in self?.touched($0) }
        if on { reader?.start() } else { reader?.stop() }
        if isOn != on { isOn = on }
    }

    private func registerShortcut() {
        hotKey?.unregister()
        hotKey = HotKey(key: config.shortcut.key, modifiers: config.shortcut.modifiers)
        shortcutTaken = hotKey == nil
    }

    private func connect() {
        guard tap == nil, AXIsProcessTrusted() else { return }
        let types: [CGEventType] = [.keyDown, .mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, info in
            let controller = Unmanaged<PadController>.fromOpaque(info!).takeUnretainedValue()
            // The tap runs on the main run loop.
            let swallow = MainActor.assumeIsolated { controller.shouldSwallow(type, event) }
            return swallow ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        self.tap = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        trusted = true
        permissionTimer?.invalidate()
    }

    // MARK: Pointer

    func shouldSwallow(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            letGo()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .keyDown:
            // A palm on the trackpad while typing isn't meant for the pad. Which key it was is never looked at.
            if isOn, event.getIntegerValueField(.eventSourceUserData) != Keys.marker { lastTyped = Date(); letGo() }
        case .mouseMoved:
            guard let anchor, engine.ownsTouch else { return false }
            if hypot(event.location.x - anchor.x, event.location.y - anchor.y) > 1 { CGWarpMouseCursorPosition(anchor) }
            return true
        case .leftMouseDown:
            if engine.isResting { letGo(); return false }
            swallowedPress = engine.ownsTouch || Date() < ignoreClicksUntil
            return swallowedPress
        case .leftMouseDragged:
            return swallowedPress
        case .leftMouseUp:
            defer { swallowedPress = false }
            return swallowedPress
        default: break
        }
        return false
    }

    /// Gives the current touch, if the pad has one, back to macOS.
    private func letGo() {
        endHold()
        if engine.ownsTouch { engine.handToSystem() }
        freezePointer(false)
    }

    private func freezePointer(_ freeze: Bool) {
        guard freeze != (anchor != nil) else { return }
        anchor = freeze ? CGEvent(source: nil)?.location : nil
        CGAssociateMouseAndMouseCursorPosition(freeze ? 0 : 1)
    }

    // MARK: Touches

    func touched(_ touches: [Touch]) {
        guard isOn else { return }
        if config.showLayout { fingers.touches = touches }
        let wasUsing = engine.ownsTouch && !engine.isResting
        let outputs = engine.update(touches, shapes: config.drawShapes)
        if engine.ownsTouch, Date().timeIntervalSince(lastTyped) < 0.4 { engine.handToSystem() }
        if wasUsing && engine.mode == .idle { ignoreClicksUntil = Date().addingTimeInterval(0.4) }
        if engine.ownsTouch && anchor == nil { sliderRemainder = 0 }
        freezePointer(engine.ownsTouch)
        outputs.forEach(handle)
        if case .button(let index, _) = engine.mode, config.buttons[index].skipDirection != 0 {
            if holdTimer == nil { startHold(config.buttons[index]) }
        } else {
            endHold()
        }
    }

    /// Keeps skipping while a finger rests on a skip button.
    private func startHold(_ action: Action) {
        let timer = Timer(fire: Date().addingTimeInterval(0.4), interval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                // The limit is for a trackpad that disconnects mid-hold and never reports the finger lifting.
                guard let self, self.skips < 120 else { return }
                self.skip(action)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        holdTimer = timer
    }

    private func endHold() {
        holdTimer?.invalidate()
        holdTimer = nil
        skips = 0
    }

    private func skip(_ action: Action) {
        run(action)
        skips += 1
        onSkip?(action.skipDirection * skips * config.skipSeconds)
    }

    private func handle(_ output: PadEngine.Output) {
        switch output {
        case .press(let index):
            let action = config.buttons[index]
            if action.skipDirection == 0 { run(action) } else if skips == 0 { skip(action) } // a hold has already skipped
            endHold()
        case .shape(let points): Shape.recognize(points).flatMap { config.shapes[$0.rawValue] }.map(run)
        case .slide(let side, let amount):
            slide(side == .left ? config.left : config.right, config.travel(side, amount))
        }
    }

    private func slide(_ action: SliderAction, _ amount: CGFloat) {
        if action == .brightness, let level = Brightness.level {
            let new = min(1, max(0, level + Float(amount)))
            Brightness.level = new
            onLevel?(action, new)
        } else if let steps = action.steps { // without a readable level, brightness uses the keys and macOS shows it
            let count = whole(amount * steps)
            for _ in 0..<abs(count) { action.step(up: count > 0) }
        } else if action == .volume, let level = Volume.level {
            if amount > 0 { Volume.unmute() }
            let new = min(1, max(0, level + Float(amount)))
            Volume.level = new
            onLevel?(action, new)
        } else if action == .scroll {
            let pixels = whole(amount * 1500)
            if pixels != 0 { Keys.scroll(Int32(pixels)) }
        }
    }

    /// Adds to what's left of earlier small moves and takes out the whole steps.
    private func whole(_ amount: CGFloat) -> Int {
        sliderRemainder += amount
        let whole = sliderRemainder.rounded(.towardZero)
        sliderRemainder -= whole
        return Int(whole)
    }
}
