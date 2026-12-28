<p align="center">
  <img src="docs/icon.png" width="128" alt="MiddleFinger icon: a cartoon glove resting three fingers on a Magic Mouse">
</p>

<h1 align="center">MiddleFinger</h1>

<p align="center">Click your Magic Mouse or trackpad with three fingers to get a middle click.</p>

<p align="center"><a href="https://middlefinger.click">middlefinger.click</a></p>

A tiny macOS menu bar app. Open links in new tabs, close tabs, and middle-drag in apps that support it. No settings to learn, no network access.

## Install

1. [Download MiddleFinger](https://github.com/diegotl/MiddleFinger/releases/latest/download/MiddleFinger.zip) and unzip it.
2. Move it to your Applications folder and open it.

You need macOS 14 or later and a Magic Mouse or trackpad.

### Build it yourself

You need Xcode 26 or later.

```sh
git clone https://github.com/diegotl/MiddleFinger.git
cd MiddleFinger
make app
cp -R build/MiddleFinger.app /Applications/
open /Applications/MiddleFinger.app
```

## Allow access

MiddleFinger has to change clicks in other apps, so macOS needs your permission. The app shows these steps when it opens:

- **macOS 27.3 or later:** in System Settings → Privacy & Security → System & App Protection Override, click **+**, choose MiddleFinger, then **Override System Protections**.
- **Earlier versions:** turn on MiddleFinger in System Settings → Privacy & Security → Accessibility.

macOS shows a broad warning for this permission. MiddleFinger only reads touches on the mouse and trackpad and changes mouse clicks.

## Use it

Rest three fingers on the mouse or trackpad and click. One, two or four fingers work as usual. On a trackpad, press until it clicks. If you use Tap to Click, a three-finger tap works too, unless you've set that tap to Look Up.

Trackpad clicks stay off while macOS three-finger drag is on, because macOS reports those drags as clicks. To use them, turn it off in System Settings → Accessibility → Pointer Control → Trackpad Options. If you only want the mouse, untick **Trackpad Click** in the menu.

Prefer a ruder menu bar icon? Choose **Icon → Middle Finger** from the menu. **Open at Login** starts MiddleFinger with your Mac.

## Good to know

- On a trackpad, a two-finger right-click with your thumb resting on it counts as three fingers, so it gives a middle click. If that bothers you, untick **Trackpad Click** in the menu.
- It reads touches through Apple's private `MultitouchSupport` framework, so a macOS update could break it, and it can't be on the App Store.
- If you build it yourself without an Apple certificate, you may need to allow access again after each rebuild.

## Develop

`make test` runs the tests. `make app` builds the app into `build/`.

## Support

Is MiddleFinger useful to you? [Buy me a coffee](https://buymeacoffee.com/diegotrevisan) ☕️

## License

[MIT](LICENSE)
