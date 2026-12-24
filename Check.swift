import AppKit
import Carbon.HIToolbox
import SwiftUI

/// `HoldPad --check preview.png`: tests the pad's logic and draws the notifications to a file. Presses no keys.
@MainActor
func selfCheck(preview path: String) throws {
    func run(_ frames: [[Touch]], shapes: Bool = true) -> [PadEngine.Output] {
        var engine = PadEngine()
        return frames.flatMap { engine.update($0, shapes: shapes) }
    }
    func at(_ x: CGFloat, _ y: CGFloat, id: Int = 1) -> [Touch] { [Touch(id: id, x: x, y: y)] }

    // Buttons fire on a tap; moving away means the pointer was meant.
    precondition(run([at(0.1, 0.9), []]) == [.press(0)])
    precondition(run([at(1, 1), at(0.99, 0.99), []]) == [.press(2)])
    precondition(run([at(0.5, 0.9), at(0.6, 0.9), []]) == [])
    precondition(run([at(0.1, 0.9, id: 1), at(0.5, 0.9, id: 2), []]) == [.press(0), .press(1)])
    // Edges slide up and down, even if the finger then drifts inwards. Sideways is the pointer.
    precondition(run([at(0.05, 0.25), at(0.05, 0.5), at(0.3, 0.75), []]) == [.slide(.left, 0.25), .slide(.left, 0.25)])
    precondition(run([at(0.95, 0.5), at(0.95, 0.25), []]) == [.slide(.right, -0.25)])
    precondition(run([at(0.05, 0.5), at(0.15, 0.52), at(0.15, 0.7), []]) == [])
    precondition(run([at(0.05, 0.5), at(0.05, 0.51), []]) == [])
    // Two fingers are macOS's until all lift.
    let two = at(0.05, 0.2) + at(0.5, 0.5, id: 2)
    precondition(run([at(0.05, 0.2), two, at(0.05, 0.6), []]) == [])
    precondition(run([two, [], at(0.1, 0.9), []]) == [.press(0)])
    // The middle draws only when asked to, and a touch that starts there never becomes a slide.
    precondition(run([at(0.5, 0.5), at(0.51, 0.5), []]) == [])
    precondition(run([at(0.5, 0.3), at(0.5, 0.6), []]).count == 1)
    precondition(run([at(0.5, 0.3), at(0.05, 0.3), at(0.05, 0.9), []], shapes: false) == [])

    // Shapes, drawn unevenly by a slightly shaky hand.
    var seed: UInt64 = 7
    func noise() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 40) / CGFloat(1 << 24) - 0.5 }
    func draw(_ corners: [(CGFloat, CGFloat)], shake: CGFloat = 0.02) -> [CGPoint] {
        zip(corners, corners.dropFirst()).flatMap { a, b in (0..<20).map { i in
            let t = pow(CGFloat(i) / 20, 1.3)
            return CGPoint(x: a.0 + (b.0 - a.0) * t + noise() * shake, y: a.1 + (b.1 - a.1) * t + noise() * shake)
        } }
    }
    for _ in 0..<50 {
        let start = noise() * 6, way: CGFloat = noise() > 0 ? 1 : -1, squash = 1 + noise() * 0.4
        let circle = (0...40).map { i -> CGPoint in
            let a = start + way * CGFloat(i) / 40 * 6.1
            return CGPoint(x: 0.8 + 0.25 * cos(a) * squash + noise() * 0.02, y: 0.4 + 0.25 * sin(a) + noise() * 0.02)
        }
        precondition(Shape.recognize(circle) == .circle)
        let wobble = noise() * 0.1
        precondition(Shape.recognize(draw([(0.5, 0.35), (0.65 + wobble, 0.15), (1, 0.6)])) == .tick)
        precondition(Shape.recognize(draw([(0.5, 0.6), (0.9 + wobble, 0.6), (0.5, 0.2), (0.9, 0.2)])) == .z)
        precondition(Shape.recognize(draw([(0.8, 0.2), (0.8 + wobble, 0.7)])) == .up)
        precondition(Shape.recognize(draw([(0.8, 0.7), (0.8 + wobble, 0.2)])) == .down)
    }
    precondition(Shape.recognize(draw([(0.4, 0.4), (1.2, 0.4)])) == nil) // sideways
    precondition(Shape.recognize(draw([(0.4, 0.2), (0.6, 0.6), (0.8, 0.2), (1, 0.6), (1.2, 0.2)])) == nil) // zigzag
    precondition(Shape.recognize([]) == nil && Shape.recognize([.zero, .zero]) == nil)

    let config = Config()
    precondition(try! JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config)) == config)
    // Settings from the version with a hold key still load.
    let old = try! JSONDecoder().decode(Config.self, from: Data(#"{"key":"fn","left":"Scroll","buttons":["Mute","Copy","Undo"]}"#.utf8))
    precondition(old.left == .scroll && old.right == .volume && old.buttons == [.mute, .copy, .undo] && old.shortcut == .t && !old.showLayout)

    // Each edge has its own speed: normal covers the full range in one slide.
    var fast = Config()
    fast.rightSpeed = 2
    precondition(abs(fast.travel(.left, PadEngine.top) - 1) < 0.001 && abs(fast.travel(.right, -PadEngine.top) + 2) < 0.001)
    precondition(old.leftSpeed == 1 && old.rightSpeed == 1)
    let odd = try! JSONDecoder().decode(Config.self, from: Data(#"{"leftSpeed":0,"rightSpeed":99}"#.utf8))
    precondition(odd.leftSpeed == Config.speeds.lowerBound && odd.rightSpeed == Config.speeds.upperBound)

    // Shortcuts follow the letters printed on other keyboards.
    func layout(_ name: String) -> TISInputSource {
        let filter = [kTISPropertyInputSourceID as String: "com.apple.keylayout." + name] as CFDictionary
        return (TISCreateInputSourceList(filter, true).takeRetainedValue() as! [TISInputSource])[0]
    }
    let us = layout("US"), german = layout("German"), french = layout("French")
    for (character, key) in [("c", kVK_ANSI_C), ("z", kVK_ANSI_Z), ("4", kVK_ANSI_4), ("[", kVK_ANSI_LeftBracket), ("+=", kVK_ANSI_Equal)] {
        precondition(Keys.key(typing: character, on: us) == key)
    }
    precondition(Keys.key(typing: "z", on: german) == kVK_ANSI_Y && Keys.key(typing: "+=", on: german) == kVK_ANSI_RightBracket)
    precondition(Keys.key(typing: "z", on: french) == kVK_ANSI_W && Keys.key(typing: "w", on: french) == kVK_ANSI_Z)
    precondition(Keys.key(typing: "[", on: german) == nil) // needs a modifier there, so the US position is used

    // Turning the pad on and off starts and stops the trackpad reader, so do that a lot.
    guard let reader = TouchReader() else { fatalError("MultitouchSupport is not available") }
    var trackpads = 0
    for _ in 0..<30 { trackpads = reader.start(); RunLoop.main.run(until: Date().addingTimeInterval(0.02)); reader.stop() }

    // The pad takes the pointer and clicks only while it is using a touch, and always gives them back.
    var still = Config()
    still.left = .nothing // so the check changes nothing on this Mac
    let pad = PadController(config: still)
    func event(_ type: CGEventType) -> Bool {
        let event = CGEvent(source: nil)! // at the pointer's current place
        event.type = type
        return pad.shouldSwallow(type, event)
    }
    func click() -> [Bool] { [event(.leftMouseDown), event(.leftMouseDragged), event(.leftMouseUp)] }
    func slide() { pad.touched([]); pad.touched(at(0.05, 0.5)); pad.touched(at(0.05, 0.525)) }
    let free = [false, false, false], taken = [true, true, true]

    slide()
    precondition(!pad.engine.ownsTouch && !event(.mouseMoved) && click() == free) // off: an ordinary trackpad
    pad.turn(on: true)
    precondition(!event(.mouseMoved) && click() == free) // on, no finger
    pad.touched(at(0.5, 0.5))
    pad.touched(at(0.6, 0.6))
    precondition(pad.config.drawShapes || !event(.mouseMoved) && click() == free) // on, moving the pointer
    pad.touched([])
    pad.touched(at(0.05, 0.5))
    precondition(click() == free) // a click at the edge without sliding
    slide()
    precondition(event(.mouseMoved) && click() == taken)
    pad.turn(on: false) // turned off with a finger still down
    precondition(!pad.engine.ownsTouch && !event(.mouseMoved) && click() == free)
    pad.turn(on: true)
    slide()
    precondition(event(.mouseMoved))
    precondition(!event(.keyDown) && !event(.mouseMoved)) // typing lets go
    slide()
    precondition(!pad.engine.ownsTouch) // and a palm right after typing is ignored
    precondition(pad.fingers.touches.isEmpty) // only followed for the layout picture
    pad.turn(on: false)

    // A tap skips once, a hold keeps skipping until the finger lifts, moves away or something is typed.
    let video = PadController(config: Config())
    var ran: [Action] = [], totals: [Int] = []
    video.run = { ran.append($0) }
    video.onSkip = { totals.append($0) }
    func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
    func result() -> ([Action], [Int]) { defer { ran = []; totals = [] }; return (ran, totals) }
    video.turn(on: true)
    video.touched([]); video.touched(at(0.9, 0.9)); wait(0.1); video.touched([])
    precondition(result() == ([.skipForward], [5]))
    video.touched(at(0.1, 0.9)); wait(1); video.touched([]); wait(0.4)
    var (held, sums) = result()
    precondition(held.count >= 2 && held.allSatisfy { $0 == .skipBack } && sums == held.indices.map { -5 * ($0 + 1) })
    video.touched(at(0.5, 0.9)); wait(0.8); video.touched([])
    precondition(result() == ([.playPause], [])) // only skips repeat
    for interrupt in [{ video.touched(at(0.9, 0.5)) }, { _ = video.shouldSwallow(.keyDown, CGEvent(source: nil)!) }, { video.turn(on: false) }] {
        video.touched([]); video.touched(at(0.9, 0.9)); wait(0.5)
        interrupt()
        (held, sums) = result()
        precondition(held == [.skipForward])
        wait(0.4); video.touched([])
        precondition(result() == ([], []))
    }

    var shown = Config()
    shown.showLayout = true
    let picture = PadController(config: shown)
    picture.fingers.touches = at(0.95, 0.5)
    let renderer = ImageRenderer(content: VStack(spacing: 12) {
        NoticeView(isOn: true, shortcut: config.shortcut.rawValue)
        NoticeView(isOn: false, shortcut: config.shortcut.rawValue)
        LevelView(action: .volume, level: 0.5)
        LevelView(action: .brightness, level: 1)
        LevelView(action: .volume, level: 0)
        SkipView(seconds: 15)
        SkipView(seconds: -600)
        LayoutView(pad: picture, fingers: picture.fingers)
    }.padding(20).background(.white))
    renderer.scale = 2
    guard let tiff = renderer.nsImage?.tiffRepresentation,
          let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    try png.write(to: URL(fileURLWithPath: path))
    print("ok: \(trackpads) trackpad(s), volume \(Volume.level.map { "\(Int($0 * 100))" } ?? "none")")
}
