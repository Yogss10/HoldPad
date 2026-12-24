import AppKit
import AudioToolbox
import Carbon.HIToolbox

/// Reads raw finger positions through Apple's private MultitouchSupport framework; macOS has no
/// public way to do this while another app is in front. Runs only while the pad is on.
@MainActor
final class TouchReader {
    private typealias Callback = @convention(c) (UnsafeRawPointer?, UnsafeRawPointer?, Int32, Double, Int32) -> Int32
    private typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
    private typealias Register = @convention(c) (UnsafeRawPointer, Callback) -> Void
    private typealias Start = @convention(c) (UnsafeRawPointer, Int32) -> Int32
    private typealias Stop = @convention(c) (UnsafeRawPointer) -> Int32

    static var onTouches: (@MainActor ([Touch]) -> Void)?

    private let createList: CreateList, register: Register, unregister: Register, startDevice: Start, stopDevice: Stop
    private var devices: CFArray? // kept until the next start, since a last callback can follow a stop
    private var running = false

    init?() {
        guard let lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY),
              let list = dlsym(lib, "MTDeviceCreateList"), let reg = dlsym(lib, "MTRegisterContactFrameCallback"),
              let unreg = dlsym(lib, "MTUnregisterContactFrameCallback"),
              let start = dlsym(lib, "MTDeviceStart"), let stop = dlsym(lib, "MTDeviceStop") else { return nil }
        createList = unsafeBitCast(list, to: CreateList.self)
        register = unsafeBitCast(reg, to: Register.self)
        unregister = unsafeBitCast(unreg, to: Register.self)
        startDevice = unsafeBitCast(start, to: Start.self)
        stopDevice = unsafeBitCast(stop, to: Stop.self)
    }

    private static let callback: Callback = { _, data, count, _, _ in
        // Layout of one 96-byte contact: id at 16, state at 20, x and y (Float, 0...1) at 32 and 36.
        let touches: [Touch] = (0..<Int(count)).compactMap { i in
            guard let contact = data?.advanced(by: i * 96) else { return nil }
            let state = contact.load(fromByteOffset: 20, as: Int32.self)
            guard state == 3 || state == 4 else { return nil } // landing or touching, not hovering or lifting
            return Touch(id: Int(contact.load(fromByteOffset: 16, as: Int32.self)),
                         x: CGFloat(contact.load(fromByteOffset: 32, as: Float.self)),
                         y: CGFloat(contact.load(fromByteOffset: 36, as: Float.self)))
        }
        DispatchQueue.main.async { TouchReader.onTouches?(touches) }
        return 0
    }

    /// Returns how many trackpads started. Looking them up each time picks up a newly connected one.
    @discardableResult
    func start() -> Int {
        stop()
        devices = createList()?.takeRetainedValue()
        running = true
        var started = 0
        forEachDevice { register($0, Self.callback); if startDevice($0, 0) == 0 { started += 1 } }
        return started
    }

    func stop() {
        guard running else { return }
        running = false
        forEachDevice { unregister($0, Self.callback); _ = stopDevice($0) }
    }

    private func forEachDevice(_ body: (UnsafeRawPointer) -> Void) {
        guard let devices else { return }
        for i in 0..<CFArrayGetCount(devices) { CFArrayGetValueAtIndex(devices, i).map(body) }
    }
}

enum Action: String, CaseIterable, Codable {
    case nothing = "Nothing"
    case playPause = "Play/Pause", next = "Next Track", previous = "Previous Track", mute = "Mute"
    case skipBack = "Skip Back (←)", skipForward = "Skip Forward (→)"
    case missionControl = "Mission Control", spotlight = "Spotlight", screenshot = "Screenshot", lock = "Lock Screen"
    case copy = "Copy", paste = "Paste", undo = "Undo", redo = "Redo"
    case newTab = "New Tab", closeTab = "Close Tab", reopenTab = "Reopen Tab", back = "Back", forward = "Forward"


    /// Which way this skips in a video, or 0.
    var skipDirection: Int { self == .skipForward ? 1 : self == .skipBack ? -1 : 0 }

    func run() {
        switch self {
        case .nothing: break
        case .playPause: Keys.media(NX_KEYTYPE_PLAY)
        case .next: Keys.media(NX_KEYTYPE_NEXT)
        case .previous: Keys.media(NX_KEYTYPE_PREVIOUS)
        case .mute: Keys.media(NX_KEYTYPE_MUTE)
        // Video players skip a few seconds on the arrow keys. Real ones carry these two flags.
        case .skipBack: Keys.press(kVK_LeftArrow, [.maskNumericPad, .maskSecondaryFn])
        case .skipForward: Keys.press(kVK_RightArrow, [.maskNumericPad, .maskSecondaryFn])
        case .missionControl:
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Mission Control.app"), configuration: .init())
        case .spotlight: Keys.press(kVK_Space, .maskCommand)
        case .screenshot: Keys.press("4", at: kVK_ANSI_4, [.maskCommand, .maskShift])
        case .lock: Keys.press("q", at: kVK_ANSI_Q, [.maskCommand, .maskControl])
        case .copy: Keys.press("c", at: kVK_ANSI_C, .maskCommand)
        case .paste: Keys.press("v", at: kVK_ANSI_V, .maskCommand)
        case .undo: Keys.press("z", at: kVK_ANSI_Z, .maskCommand)
        case .redo: Keys.press("z", at: kVK_ANSI_Z, [.maskCommand, .maskShift])
        case .newTab: Keys.press("t", at: kVK_ANSI_T, .maskCommand)
        case .closeTab: Keys.press("w", at: kVK_ANSI_W, .maskCommand)
        case .reopenTab: Keys.press("t", at: kVK_ANSI_T, [.maskCommand, .maskShift])
        case .back: Keys.press("[", at: kVK_ANSI_LeftBracket, .maskCommand)
        case .forward: Keys.press("]", at: kVK_ANSI_RightBracket, .maskCommand)
        }
    }
}

enum SliderAction: String, CaseIterable, Codable {
    case nothing = "Nothing", volume = "Volume", brightness = "Brightness", scroll = "Scroll", zoom = "Zoom", tabs = "Switch Tabs"


    /// Steps for one full slide along the edge; nil means it moves smoothly.
    var steps: CGFloat? {
        switch self {
        case .brightness: 20
        case .zoom, .tabs: 10
        default: nil
        }
    }

    func step(up: Bool) {
        switch self {
        case .brightness: Keys.media(up ? NX_KEYTYPE_BRIGHTNESS_UP : NX_KEYTYPE_BRIGHTNESS_DOWN)
        case .zoom: Keys.press(up ? "+=" : "-", at: up ? kVK_ANSI_Equal : kVK_ANSI_Minus, .maskCommand)
        case .tabs: Keys.press(kVK_Tab, up ? .maskControl : [.maskControl, .maskShift])
        default: break
        }
    }
}

enum Keys {
    /// Marks our own key presses so the event tap doesn't mistake them for typing.
    static let marker: Int64 = 0x486F6C64

    /// Presses the key that types the first of `characters` found on the current keyboard layout, such
    /// as Z, which moves around between QWERTY, QWERTZ and AZERTY. When none is there without a
    /// modifier, uses the key in the US position, which is where macOS moves such shortcuts.
    static func press(_ characters: String, at usKey: Int, _ flags: CGEventFlags) {
        let layout = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue()
        press(layout.flatMap { key(typing: characters, on: $0) } ?? usKey, flags)
    }

    static func key(typing characters: String, on layout: TISInputSource) -> Int? {
        guard let property = TISGetInputSourceProperty(layout, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        return data.withUnsafeBytes { bytes in
            guard let table = bytes.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            let typed = (0..<kVK_ANSI_KeypadDecimal).map { key -> String in // the main keys, not the number pad
                var dead = UInt32(0), length = 0, output = [UniChar](repeating: 0, count: 4)
                UCKeyTranslate(table, UInt16(key), UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()),
                               OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, output.count, &length, &output)
                return String(utf16CodeUnits: output, count: length)
            }
            return characters.lazy.compactMap { typed.firstIndex(of: String($0)) }.first
        }
    }

    static func press(_ key: Int, _ flags: CGEventFlags) {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(key), keyDown: down) else { continue }
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: marker)
            event.post(tap: .cghidEventTap)
        }
    }

    static func media(_ key: Int32) {
        for state in [0xA, 0xB] { // down, up
            NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(state << 8)),
                               timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                               data1: Int(key) << 16 | state << 8, data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    static func scroll(_ pixels: Int32) {
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: pixels, wheel2: 0, wheel3: 0)
        event?.flags = []
        event?.post(tap: .cghidEventTap)
    }
}

enum Volume {
    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static var device: AudioObjectID? {
        var id = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        var a = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id)
        return status == noErr && id != 0 ? id : nil
    }

    /// 0...1, or nil for outputs without a volume of their own, such as many HDMI displays.
    static var level: Float? {
        get {
            guard let device else { return nil }
            var value = Float(0), size = UInt32(MemoryLayout<Float>.size)
            var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
            return AudioObjectGetPropertyData(device, &a, 0, nil, &size, &value) == noErr ? value : nil
        }
        set {
            guard let device, var value = newValue.map({ min(1, max(0, $0)) }) else { return }
            var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
            AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<Float>.size), &value)
        }
    }

    static func unmute() {
        guard let device else { return }
        var off = UInt32(0)
        var a = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &off)
    }
}

/// The first display whose brightness macOS can change, usually the built-in one. macOS has no public way
/// to read or set it, so this uses the private DisplayServices framework.
enum Brightness {
    private typealias CanChange = @convention(c) (CGDirectDisplayID) -> Bool
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let canChange = function("DisplayServicesCanChangeBrightness", as: CanChange.self)
    private static let get = function("DisplayServicesGetBrightness", as: Get.self)
    private static let set = function("DisplayServicesSetBrightness", as: Set.self)

    private static func function<T>(_ name: String, as type: T.Type) -> T? {
        library.flatMap { dlsym($0, name) }.map { unsafeBitCast($0, to: type) }
    }

    private static var display: CGDirectDisplayID? {
        guard let canChange else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), count = UInt32(0)
        CGGetOnlineDisplayList(16, &ids, &count)
        return ids.prefix(Int(count)).first { canChange($0) }
    }

    /// 0...1, or nil when it can't be read.
    static var level: Float? {
        get {
            var value = Float(0)
            guard let get, set != nil, let display, get(display, &value) == 0 else { return nil }
            return value
        }
        set {
            guard let set, let display, let newValue else { return }
            _ = set(display, min(1, max(0, newValue)))
        }
    }
}

/// A system-wide keyboard shortcut. Needs no permission, and other apps don't see the key press.
@MainActor
final class HotKey {
    static var onPress: (@MainActor () -> Void)?
    private static var handlerInstalled = false
    private var reference: EventHotKeyRef?

    /// Returns nil when macOS or another app already has the shortcut.
    init?(key: Int, modifiers: Int) {
        if !Self.handlerInstalled {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                MainActor.assumeIsolated { HotKey.onPress?() }
                return noErr
            }, 1, &type, nil, nil)
            Self.handlerInstalled = true
        }
        let id = EventHotKeyID(signature: 0x486F6C64, id: 1)
        guard RegisterEventHotKey(UInt32(key), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &reference) == noErr else { return nil }
    }

    func unregister() {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
    }
}
