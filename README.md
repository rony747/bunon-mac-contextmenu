# Bunon Context

A native macOS Finder right-click menu for converting images and videos, creating files,
opening folders in a terminal, and running custom actions.

![Convert menu preview for a JPEG](Docs/menu-v1.2.png)

## Features

- **Smart Convert menu** — only targets that fit the selection and this Mac's encoders,
  recommended formats first, plus same-format **Compress** / **Re-encode** entries.
- **Conversion Jobs** — multi-file jobs open a live progress window with **Cancel** and
  per-file results. Single-file jobs run quietly.
- **New files and terminals** — text, Markdown, Office templates, HTML, JSON, CSV and
  shell scripts; opens any installed terminal at the selected folder.
- **Custom actions** — shell commands, applications or URLs, with per-run output logs,
  action import/export and full settings backup.
- **Every visible volume** — works across the boot volume and every mounted volume, including
  files and folders in their roots, from Finder windows and the sidebar. It updates when
  drives are attached or removed, and mounted volumes keep drive-style sidebar icons.
- **Setup Status** — checks the Finder extension, ffmpeg, WebP and output location, with
  copyable install commands.

## Install

Requirements: macOS 14+, Xcode and `xcodegen` (`brew install xcodegen`). Video needs
`ffmpeg`; WebP needs `cwebp` (`brew install ffmpeg webp`). Both are optional; missing tools
simply hide their formats from the menu.

```bash
./scripts/build.sh
./scripts/install.sh
```

Enable the extension in **System Settings → General → Login Items & Extensions → Finder
Extensions → Bunon Context**. The app is ad-hoc signed, so first launch on another Mac may
need **System Settings → Privacy & Security → Open Anyway**.

Configuration and logs live in `~/Library/Application Support/Bunon Context/`; custom
action output is in `Logs/Actions/`.

## Notes

- Finder Sync extensions cannot add items to the desktop or other apps.
- Video conversion needs `ffmpeg`; WebP needs `cwebp`. Other image targets depend on the
  installed ImageIO codecs.
- The app is ad-hoc signed and not notarized.

## License

MIT.
