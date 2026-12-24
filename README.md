<img src="icon.png" width="128" alt="HoldPad icon">

# HoldPad

Turns your Mac's trackpad into a control pad whenever you want one. Press **⌃⌥T** to turn it on, and again to turn it off.

<img src="images/trackpad.png" width="640" alt="The trackpad with the controls on. Along the top: skip back, play or pause, and skip forward. Left edge: brightness. Right edge: volume. Middle: pointer.">

| With one finger | It does this to start with |
|---|---|
| Slide the left edge | Brightness |
| Slide the right edge | Volume |
| Tap the top left, middle or right | Skip back, play/pause, skip forward |
| Use the middle | Moves the pointer and clicks, as usual |

Hold a skip button to keep skipping; the total adds up on screen until you lift your finger. The volume or brightness level shows at the top right while you slide. Gestures with two or more fingers always stay macOS's own.

In Settings (the hand icon in the menu bar) you can change what each part does, how fast each edge slides, and the shortcut. **Show trackpad layout** puts a small picture of the trackpad on screen while the controls are on, with what each part does and where your finger is. You can also turn on **Draw shapes**: one finger then draws in the middle instead of moving the pointer, and a circle, tick, Z or swipe runs an action you choose.

<img src="images/settings.png" width="320" alt="HoldPad's settings: the shortcut, the trackpad layout, what each edge and top button does, slide speeds, skip length and drawing shapes.">

## Install

You need macOS 14 or later and a trackpad.

**1. Download and install**

1. Open the [latest release](https://github.com/Yogss10/HoldPad/releases/latest) and, under **Assets**, click the file ending in `.dmg`.
2. Open the downloaded file and drag **HoldPad** onto the **Applications** folder.

**2. Open it for the first time**

macOS blocks HoldPad at first, because it isn't notarized (checked by Apple), which needs a paid developer account.

1. Open HoldPad from your Applications folder. A message says **"HoldPad" Not Opened**.
2. Click **Done**. Don't click **Move to Trash**, which deletes the app.
3. Open **System Settings › Privacy & Security** and scroll down to **Security**.
4. Click **Open Anyway** next to the message about HoldPad, then confirm with your password or Touch ID.

No **Open Anyway** button? It disappears after about an hour. Open HoldPad again, click **Done**, and go straight back to that page.

**3. Allow the permission**

1. In HoldPad's window, click **Allow in System Settings…**
2. Turn **HoldPad** on in the list. [Why it needs this](#permission-and-privacy)

**4. Try it**

Press **⌃⌥T** (Control + Option + T). A message at the top right says the trackpad controls are on. Slide a finger up the right edge of the trackpad to turn up the volume.

To open HoldPad whenever you log in, add it in **System Settings › General › Login Items**.

### Update

1. Click the hand icon in the menu bar and choose **Quit HoldPad**.
2. Download the latest `.dmg`, drag HoldPad into Applications and choose **Replace**.
3. Open it and click **Open Anyway** again, as in part 2. Your settings and the permission are kept.

### Build it yourself instead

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
