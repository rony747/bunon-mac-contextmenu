# Bunon Context

A native macOS Finder right-click menu for converting images and videos, creating new
documents, and opening folders in a terminal — inspired by
[File Converter](https://file-converter.io/) for Windows.

![Bunon Context icon](Sources/Resources/AppIcon-1024.png)

![The Convert → Image menu in Finder](Docs/menu.jpg)

![Editing a custom action](Docs/action-editor.jpg)

## What it does

Right-click any file, several files, or a folder in Finder and choose **Bunon Context**:

| Menu | What it does |
| --- | --- |
| **New** | Creates a document in the current folder: text, Markdown, rich text, Word, Excel, PowerPoint, HTML, JSON, CSV, shell script. The new file is created and selected in Finder so you can rename it immediately. |
| **Convert → Image** | JPEG, PNG, WebP, HEIC, AVIF, TIFF, BMP, GIF, ICO, PDF. Works on multiple files at once. |
| **Convert → Video** | MP4 (H.264), MP4 (HEVC), MOV, WebM (VP9), MKV, animated GIF. Audio is kept by default. |
| **Convert → Image → Quality** | Maximum (95), High (85), Balanced (70), Small (50), Tiny (30). Remembered and shown with a checkmark. |
| **Convert → Image → Scale** | 100 %, 75 %, 50 %, 33 %, 25 %. |
| **Convert → Video → Quality / Resolution** | CRF presets and 100/75/50/25 % scaling. |
| **Open in Terminal** | Opens the selected folder (or the folder containing the selected file) in Terminal, iTerm2, Warp, Ghostty, VS Code, WezTerm, kitty or Alacritty — whichever are installed. |
| **Copy Path** | Copies the POSIX path(s) of the selection. |
| *your custom actions* | Shell command, application or URL, defined in Settings → Actions. |
| **Bunon Context Settings…** | Opens the settings window. |

The menu adapts to the selection: image formats only appear for images, video formats only
for videos, and **New**/terminal actions appear when a folder is targeted. While a conversion
runs, a notification reports the result; results are revealed in Finder if you want.

## Install

Requirements: macOS 14 or later. For video conversion you need `ffmpeg`
(`brew install ffmpeg`); image conversion uses ImageIO, plus `cwebp` for WebP
(`brew install webp`). Both are optional — the app finds them in common locations, and you
can set a custom path in Settings → Convert.

```bash
git clone <this repo> BunonContext
cd BunonContext
./scripts/build.sh      # xcodegen + xcodebuild (Release, ad-hoc signed)
./scripts/install.sh    # copies to /Applications and registers the Finder extension
```

Then enable the extension once:

**System Settings → General → Login Items & Extensions → Extensions → Added Extensions →
Bunon Context** (or the quicker route: open Bunon Context → General → *Finder extension* →
**Settings…**, which takes you to the right pane).

The settings window shows a green **Enabled** badge when Finder has loaded the extension.

> The app is ad-hoc signed, so the first launch may require
> **System Settings → Privacy & Security → Open Anyway**. A Developer ID signature and
> notarization are needed for distribution to other Macs.

## Use from the command line

```bash
BunonContext.app/Contents/MacOS/BunonContext --selftest       # end-to-end smoke test
BunonContext.app/Contents/MacOS/BunonContext --dump-menu FILE  # print the menu Finder would show
BunonContext.app/Contents/MacOS/BunonContext --convert-image png photo.jpg
BunonContext.app/Contents/MacOS/BunonContext --convert-video webm clip.mp4
BunonContext.app/Contents/MacOS/BunonContext --new docx ~/Desktop
```

## Settings

The settings window has five tabs:

- **General** — which sections appear in the Finder menu, what happens after a conversion
  (reveal, notification, sound), where converted files are saved (next to the original, a
  `Converted` subfolder, or a fixed folder), and the Finder extension status. The sound
  preference works independently of notifications.
- **Convert** — image format/quality/scale/rotation/maximum size/power-of-two clamping, video
  format/CRF/resolution/encoder speed/audio, GIF frame rate, and the ffmpeg path.
- **Menu** — menu title, whether quality and scale submenus appear, which new-file types are
  offered, and which terminals are listed with a default.
- **Actions** — custom context-menu entries. Each action has a title, an SF Symbol, a scope
  (any selection, files only, folders only, images only, or videos only) and one of three
  kinds: shell command, open an application, or open a URL. Shell commands receive:
  - `BUNON_TARGET_DIR` — the folder the action applies to
  - `BUNON_SELECTED_PATHS` — newline-separated selection
  - `BUNON_FIRST_PATH` — the first selected path
- **About** — version, menu item counts, log and config shortcuts.

## How it is put together

```
BunonContext.app
├── BunonContext            host app (menu bar item + settings window)
└── Contents/PlugIns/
    └── BunonFinderSync.appex   Finder Sync extension (the menu)
```

Finder Sync extensions are the only supported way to add a top-level Finder context menu, and
macOS requires them to be **sandboxed**. The extension therefore cannot spawn `ffmpeg` or
write outside its container. It hands work to the host app:

1. The extension writes a tiny JSON request into its container
   (`…/Requests/<uuid>.json`) and opens `bunoncontext://request?id=<uuid>`.
2. The host app (unsandboxed) consumes the request and runs the action — conversion jobs are
   spawned as short-lived copies of the host binary (`--run-job`), so a long encode survives
   Finder unloading the extension.
3. The extension reads a mirrored copy of the configuration from its container; the host
   app keeps that copy in sync whenever settings change (`com.bunon.context.configDidChange`
   distributed notification).

Everything shared by both processes lives in `Sources/Shared`; the menu itself is built by
the pure `MenuBuilder` so it can be dumped and tested without Finder.

Config: `~/Library/Application Support/Bunon Context/config.json` (logs next to it in
`Logs/`).

## What the reverse engineering of File Converter showed

The Windows app is a WiX MSI containing `FileConverter.exe` (WPF), a SharpShell
`FileConverterExtension.dll`, Magick.NET and `ffmpeg.exe`. Its behavior is driven by
`Settings.default.xml`, which defines 76 conversion presets as
`(Name, OutputType, InputTypes[], Settings, OutputFileNameTemplate)`; a preset name may
contain `/` to nest submenus. The shell extension builds them into one root menu and enables a
preset only when every selected file matches its input types — the same rule Bunon Context
uses when it decides whether to show the Convert menu.

Useful mappings taken from that analysis:

| File Converter | Bunon Context |
| --- | --- |
| `ImageQuality` (JPG/WebP 40, AVIF 50, else 95) | Image → Quality presets, default 85 |
| `ImageScale`, `ImageMaximumSize`, `ImageRotation`, `ImageClampSizePowerOf2` | Same options in Settings → Convert and the Scale submenu |
| `VideoQuality` (CRF), `VideoEncodingSpeed`, `VideoScale` | Video quality/encoder speed/resolution presets |
| `AudioBitrate` (155 kbps), `EnableAudio` | AAC 160 kbps when *Keep audio* is on |
| `VideoFramesPerSecond` (15) for GIF | 15 fps animated GIF |
| Nested preset folders | Convert → Image/Video → format, plus Quality/Scale submenus |
| "Configure presets…" | Bunon Context Settings… |

Unlike the original, presets are not a user-editable list: the menu is generated from the
formats the app supports, and custom behavior is added through Actions instead.

## Limitations

- Images: WebP encoding needs `cwebp` (ImageIO has no WebP encoder); AVIF depends on the
  installed ImageIO codecs.
- Video: everything is delegated to `ffmpeg`; without it the Convert → Video menu explains
  what to install.
- Finder Sync extensions cannot add items to the *desktop* context menu or to other apps.
- No App Store distribution: the host app must stay unsandboxed to run external tools.

## License

MIT.
