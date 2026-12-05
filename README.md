# BusyPeasy

A macOS app that controls the BUSY Bar and the lights in your room: it shows widgets on the bar's screen, plays
sounds, blinks the status LED, turns Govee lamps on and colors them, moves the lights with the music and draws
pictures with AI. Everything works directly over the local network, with no cloud and no smart home hub.

## Getting started

```bash
./build.sh app --install    # build and install into /Applications
```

On first launch, macOS asks for local network access. Allow it, or the app cannot see the bar or the lamps.
The bar is found automatically (over USB at 10.0.4.20, over Wi-Fi at busybar.local). Govee lamps need "LAN Control"
turned on in the Govee Home app (lamp → settings).

Widgets on the bar, rules and light sync work only while BusyPeasy is running. You can close the window: the app
stays in the menu bar. Launch at login is in Settings (⌘,).

## Sections

| Section | What it has |
|---------|-------------|
| Screen | Bar pages: one widget on the whole screen, two at 1/2 or three at 1/3. Automatic page rotation, a message on the bar. |
| Widgets | A library of ready-made widgets and your own. Editor: layers (text, icon, bar, chart, rectangle, picture, spectrum), live values in `{{braces}}`, a separate layout for each size, settings, reactions with sound and the LED. Import and export as JSON. |
| Lights | Lamp list, on/off switch, brightness, color, warm/cool white, rooms, scenes. |
| Music | Lights and the bar's screen follow the Mac's sound. |
| Automation | Rules: work started / break / pause / session ended → lights, sound, LED, message, page. |
| Sound and LED | Volume, built-in sounds, your own melodies from notes, sound from an audio file, LED blinking. |
| AI Studio | Pictures and widgets from a description: OpenAI, Claude, a local model in LM Studio. |
| Device | Address, API password, brightness, name, timer, bar buttons. |

Commands for Shortcuts, Spotlight and Siri: message on the bar, open a page, turn widgets on/off, all lights,
light scene, sound, start and stop a BUSY session. The Focus filter ("BUSY Bar and lights") is in System Settings →
Focus → the Focus you want → Focus Filters.

Remote control over **MCP** (Model Context Protocol): the Telegram bot Dictator, Claude and other AI agents can
show messages, switch pages, and control lights, sound and the BUSY timer. Turn it on in Settings
(⌘, → Control). Details are in `docs/MCP.md`.

The interface language is Russian or English: it follows the system, or your choice in Settings (⌘, → General → Language).
BusyPeasy говорит по-русски и по-английски: как в системе или по выбору в настройках (⌘, → Основные → Язык).

## Good to know

- The bar's screen is 72×16 LEDs. The app draws each frame itself (with its own pixel fonts, Cyrillic included) and
  sends it whole, about 20–60 ms per frame. Frames are not written to the bar's flash memory.
- The default draw priority is 60: widgets show over the bar's clock but give way to the BUSY timer (90).
- Sounds made in the app are uploaded to the app's folder on the bar the first time they play.
- App files: `~/Library/Application Support/BusyPeasy/` (pages, your widgets, sounds, pictures, lamps, rules).
  The bar password and AI keys are in the Keychain.

## Development

```bash
./build.sh build          # quick build check
./build.sh test           # tests
./build.sh sheet          # every widget at every size → build/sheets/*.png
./build.sh shots          # screenshots of every window section → build/shots/*.png
```

Checks on real hardware (run the built app with a flag):
`--bar-test` (draws pages and compares them with what the bar shows), `--sound-test` (quietly plays a melody and
a built-in sound), `--busy-test` (starts a session for three seconds), `--lights-test` (finds lamps and reads their state).

How the code is put together, the widget format, and how to add a data source or a lamp driver: `docs/ARCHITECTURE.md`.

The fonts are public domain (X11 misc-fixed) and live in `BusyPeasy/Resources/Fonts`.
