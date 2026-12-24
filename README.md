<img src="icon.png" width="128" alt="HoldPad icon">

# HoldPad

Turns your Mac's trackpad into a control pad whenever you want one. Press **⌃⌥T** to turn it on, and again to turn it off.

| With one finger | It does this to start with |
|---|---|
| Slide the left edge | Brightness |
| Slide the right edge | Volume |
| Tap the top left, middle or right | Skip back, play/pause, skip forward |
| Use the middle | Moves the pointer and clicks, as usual |

Hold a skip button to keep skipping; the total adds up on screen until you lift your finger. The volume or brightness level shows at the top right while you slide. Gestures with two or more fingers always stay macOS's own.

In Settings (the hand icon in the menu bar) you can change what each part does, how fast each edge slides, and the shortcut. **Show trackpad layout** puts a small picture of the trackpad on screen while the controls are on, with what each part does and where your finger is. You can also turn on **Draw shapes**: one finger then draws in the middle instead of moving the pointer, and a circle, tick, Z or swipe runs an action you choose.

## Install

You need macOS 14 or later and a trackpad.

1. Download the latest `.dmg` from Releases, open it and drag HoldPad into Applications.
2. Open HoldPad. macOS says it can't verify the app, because it isn't notarized by Apple. Click **Done**, not **Move to Trash**.
3. In **System Settings › Privacy & Security**, scroll down and click **Open Anyway** next to HoldPad.
4. In HoldPad's window, click **Allow in System Settings…** and turn HoldPad on.

To open it whenever you log in, add it in **System Settings › General › Login Items**.

### Or build it yourself

With Apple's Command Line Tools (`xcode-select --install`):

```sh
./build.sh
open HoldPad.app
```

`./package.sh` makes the `.dmg`.

macOS ties the Accessibility permission to the app's signature, so it asks again after every build. To avoid that, create a code signing certificate named `HoldPad Signing` in Keychain Access (Certificate Assistant › Create a Certificate › Code Signing). Keep it private: an app signed with it can use HoldPad's permission.

## Permission and privacy

HoldPad needs **Accessibility** to hold the pointer still during a slide and to press keys for you. macOS 27 calls this page *Device Control and Data Access* (27.0 to 27.2) or *System & App Protection Override* (27.3 and later).

- It doesn't go online.
- Touches are read only while the controls are on, and are never saved.
- It notices *that* you're typing, so it can ignore your palm, but not *what* you type.

## Limits

- It reads the trackpad through MultitouchSupport, a private Apple framework, because macOS has no public way to do this across apps. It sets brightness through another, DisplayServices. A macOS update could break either.
- Skip back and forward press the ← and → keys, so the video has to be in front, and how far it skips depends on the player.
- While the controls are on, a tap at the very top of the trackpad presses a button instead of clicking.
- It has been tested on one Apple silicon MacBook with macOS 27.0. Intel Macs, Magic Trackpads and earlier versions of macOS should work but haven't been tried.

## Licence

[MIT](LICENSE)
