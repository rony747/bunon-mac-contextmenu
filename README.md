# Bunon Context

A native macOS Finder right-click menu for converting images and videos, creating new
documents, and opening folders in a terminal — inspired by
[File Converter](https://file-converter.io/) for Windows.

![Bunon Context icon](Sources/Resources/AppIcon-1024.png)

![Convert menu layout preview for a JPEG](Docs/menu-v1.2.png)

*Convert menu layout preview for a JPEG. The live menu is rendered natively by Finder; this
figure is generated from the app's own menu builder.*

![The Conversion Jobs window](Docs/jobs.png)

![Editing a custom action](Docs/action-editor-v1.2.png)

## What it does

Right-click any file, several files, or a folder in Finder and choose **Bunon Context**:

| Menu | What it does |
| --- | --- |
| **New** | Creates a document in the current folder: text, Markdown, rich text, Word, Excel, PowerPoint, HTML, JSON, CSV, shell script. The new file is created and selected in Finder so you can rename it immediately. |
| **Convert** (image selection) | Image targets appear directly under Convert. A homogeneous selection gets a **Recommended** section and a labelled **Compress** / **Re-encode** entry for the format the files already use. Encoders that are not installed are never shown. |
| **Convert** (video selection) | MP4 (H.264), MP4 (HEVC), MOV, WebM (VP9), MKV and animated GIF. An MP4 source hides plain MP4 (H.264) but still offers MP4 (HEVC) and Re-encode MP4 (H.264). |
| **Convert** (mixed image + video) | Image and Video submenus keep each kind's targets separate. Other selected items are ignored and noted in the menu. |
| **Quality / Scale / Resolution** | Image quality presets (Maximum 95 to Tiny 30), CRF presets for video, and 100/75/50/25 % scaling. Choices are remembered and shown with a checkmark. |
| **Open in Terminal** | Opens the selected folder (or the folder containing the selected file) in Terminal, iTerm2, Warp, Ghostty, VS Code, WezTerm, kitty or Alacritty — whichever are installed. |
| **Copy Path** | Copies the POSIX path(s) of the selection, or the current folder when clicking a folder's empty area. |
| *your custom actions* | Shell command, application or URL, defined in Settings → Actions. Shell and application output is logged. |
| **Bunon Context Settings…** | Opens the settings window. |

The menu adapts to the selection: image targets only appear for images, video targets only
for videos, and paths that cannot be converted are skipped. **New** and terminal actions
appear when a folder is targeted. When the selection can be converted, **Convert** is listed
above **New**; otherwise **New** keeps the top spot.

Conversion suggestions are checked against what this Mac can actually encode. WebP is only
offered when `cwebp` is installed, and the image targets follow ImageIO's available output
types. If `ffmpeg` is missing, the video choices turn into a direct link to Settings instead of
offering conversions that would fail. The preferred format from Settings is listed first, and
a `Recommended` section is added for files whose current format is known.

### Conversion Jobs

Starting a **multi-file** conversion opens **Conversion Jobs** (this can be turned off under
Settings → General → After converting). Single-file conversions run without opening the
window; open **Conversion Jobs…** from the menu-bar item or Settings whenever you want to
watch or cancel one. The window shows:

- live per-file progress for each job, including ffmpeg's progress inside a video;
- a **Cancel** button that terminates the running ffmpeg process and removes its partial output;
- per-file results — every converted output with a Reveal button, and failures with their
  error messages;
- a **Clear Finished** action for clearing the history. Running jobs and a Cancel shortcut
  are also available from the menu-bar item. A job flips to its final state as soon as the
  worker finishes rather than waiting for the next progress refresh.

The conversion itself still runs in a short-lived copy of the app binary, so quitting the host
app does not stop an encode. Jobs and their results are tracked through status files in the
application-support folder.

## Install

Requirements: macOS 14 or later, Xcode, and `xcodegen` (`brew install xcodegen`). For video
conversion you need `ffmpeg` (`brew install ffmpeg`); image conversion uses ImageIO, plus
`cwebp` for WebP (`brew install webp`). Both are optional — the app finds them in common
locations, and you can set a custom path in Settings → Convert.

```bash
git clone <this repo> BunonContext
cd BunonContext
./scripts/build.sh      # xcodegen + xcodebuild (Release, ad-hoc signed)
./scripts/install.sh    # copies to /Applications and registers the Finder extension
```

Then enable the extension once:

**System Settings → General → Login Items & Extensions → Extensions → Added Extensions →
Bunon Context** (or the quicker route: open Bunon Context → General → *Setup Status* →
**Enable…**, which takes you to the right pane).

The Setup Status section shows the Finder extension, ffmpeg, WebP and the effective output
location at a glance. Missing tools show their install command with a **Copy** button, and
**Refresh Status** rechecks everything without restarting the app.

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
  (reveal, notification, sound, progress window for multi-file jobs), where converted files
  are saved (next to the original, a `Converted` subfolder, or a fixed folder), setup status,
  a **Launch at login** switch that starts the app quietly in the menu bar, and settings
  backup (export/import).
- **Convert** — preferred image/video format (listed first in the menu when valid), image
  quality/scale/rotation/maximum size/power-of-two clamping, video CRF/resolution/encoder
  speed/audio, GIF frame rate, and the ffmpeg path.
- **Menu** — menu title, whether quality and scale submenus appear, which new-file types are
  offered, and which terminals are listed with a default.
- **Actions** — custom context-menu entries. Each action has a title, an SF Symbol, a scope
  (any selection, files only, folders only, images only, or videos only) and one of three
  kinds: shell command, open an application, or open a URL. Application actions have a
  **Choose…** button that opens an application picker. Actions can be imported and exported as
  JSON, and shell/application output is saved to Action Logs. Shell commands receive:
  - `BUNON_TARGET_DIR` — the folder the action applies to
  - `BUNON_SELECTED_PATHS` — newline-separated selection
  - `BUNON_FIRST_PATH` — the first selected path
- **About** — version, menu item counts, log and config shortcuts.

Importing all settings replaces preferences and custom actions; importing actions appends
them as new entries.

## Logs and support files

Everything lives under `~/Library/Application Support/Bunon Context/`:

- `config.json` — the main configuration; the host mirrors a copy into the Finder extension's
  container.
- `Logs/BunonContext.log` — host and conversion log.
- `Logs/Actions/` — one log file per custom action run, including the command, working
  directory, selected paths, stdout, stderr and exit status.
- `Jobs/` — conversion job requests, cancellation markers and `.status.json` results shown in
  Conversion Jobs.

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
3. The child writes progress and per-file outcomes to `Jobs/<uuid>.status.json`. The host's
   **Conversion Jobs** window reads those files and writes a cancel marker when you press
   Cancel.
4. The extension reads a mirrored copy of the configuration from its container; the host
   app keeps that copy in sync whenever settings change (`com.bunon.context.configDidChange`
   distributed notification), and mirrors installed terminals, ffmpeg availability and the
   image/video formats the host can actually encode.

Everything shared by both processes lives in `Sources/Shared`; the menu itself is built by
the pure `MenuBuilder` so it can be dumped and tested without Finder.

Finder Sync monitoring does not cross file-system boundaries, so monitoring `/` alone misses
other volumes. The extension registers the boot volume plus every visible mounted volume and
refreshes that list when volumes are mounted, renamed or unmounted.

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
| `ImageQuality` (JPG/WebP 40, AVIF 50, else 95) | Quality presets, default 85 |
| `ImageScale`, `ImageMaximumSize`, `ImageRotation`, `ImageClampSizePowerOf2` | Same options in Settings → Convert and the Scale submenu |
| `VideoQuality` (CRF), `VideoEncodingSpeed`, `VideoScale` | Video quality/encoder speed/resolution presets |
| `AudioBitrate` (155 kbps), `EnableAudio` | AAC 160 kbps when *Keep audio* is on |
| `VideoFramesPerSecond` (15) for GIF | 15 fps animated GIF |
| Nested preset folders | Convert → format, plus Image/Video submenus for mixed selections and Quality/Scale submenus |
| "Configure presets…" | Bunon Context Settings… |

Unlike the original, presets are not a user-editable list: the menu is generated from the
formats the app supports, and custom behavior is added through Actions instead.

## Limitations

- The source format is not offered as a plain conversion target. Supported formats get a
  labelled **Compress** / **Re-encode** entry; GIF, ICO and PDF are intentionally excluded from
  same-format re-encoding (animation loss, forced square icon, or rasterizing a vector PDF).
- Images: WebP encoding needs `cwebp` (ImageIO has no WebP encoder); AVIF and HEIC depend on
  the installed ImageIO codecs. The menu hides targets that are not available, and Setup
  Status shows what is missing.
- Video: everything is delegated to `ffmpeg`. When the host cannot find it, the video
  choices become a link to Settings and explain what to install.
- Launch at login starts the app quietly in the menu bar. If you quit it manually and launch
  it again with the login item enabled, no settings window appears; open the app again to show
  it.
- To make the menu available on mounted volumes, the extension monitors those volumes. macOS
  may use the extension's icon for volumes monitored by a Finder Sync extension.
- Finder Sync extensions cannot add items to the *desktop* context menu or to other apps.
- No App Store distribution: the host app must stay unsandboxed to run external tools.

## License

MIT.
