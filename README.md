<div align="center">

<img src="Resources/AppIcon.png" width="128" height="128" alt="SocialFrame app icon">

# SocialFrame

**A native macOS photo editor that crops, straightens and exports your photos at the right size for Instagram, YouTube, Facebook, LinkedIn and X (Twitter). It runs fully offline.**

[![Latest release](https://img.shields.io/github/v/release/RizzoG99/social-media-optimiser?label=download&color=0a84ff)](https://github.com/RizzoG99/social-media-optimiser/releases/latest)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
[![CI](https://github.com/RizzoG99/social-media-optimiser/actions/workflows/ci.yml/badge.svg)](https://github.com/RizzoG99/social-media-optimiser/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

**English** · [Italiano](README.it.md)

<img src="docs/images/editor.png" alt="SocialFrame editor: Instagram presets in the sidebar, a sunset photo framed as a 1080 × 1350 portrait post, inspector on the right and a filmstrip of rated photos" width="900">

</div>

SocialFrame (repository: *social-media-optimiser*) is for people who post their own photos. Open one shot or a whole set, choose where it's going (an Instagram portrait post, a YouTube thumbnail, a LinkedIn cover…), frame it, level the horizon and export a JPEG or PNG at the exact pixel size. The app has no account, no upload and no telemetry, and your originals are never modified.

## Download

Get the latest **signed and notarized** DMG from [**Releases**](https://github.com/RizzoG99/social-media-optimiser/releases/latest):

- `SocialFrame-<version>-universal.dmg` runs on Apple silicon and Intel Macs.
- `SocialFrame-<version>-arm64.dmg` is a smaller download for Apple silicon only.

Open the DMG and drag SocialFrame to Applications. It needs macOS 14 Sonoma or later. The interface is in English and Italian.

## Features

- **27 social presets** for Instagram, YouTube, Facebook, LinkedIn and X: posts, stories, Reel/Shorts covers, thumbnails, profile pictures and banners. Each preset shows its pixel size, aspect ratio and the date its source was last checked.
- **Frame by dragging.** Pan, pinch to zoom, crop with eight handles, rotate in 90° steps and use composition grids (rule of thirds, golden section, center, diagonals, fine grid).
- **Auto Straighten** estimates the horizon on your Mac with Apple's Vision framework, as a single step you can undo. You can also level by hand with a precise slider.
- **Clone Stamp** removes small distractions by copying pixels from another part of your own photo. No generative AI is involved.
- **Photo sets.** Open many photos or a folder, move through them in the filmstrip and rate them *Like* / *Dislike* with `P` / `X`. **Export All** saves every photo except those marked *Dislike*, each with its own preset and edits.
- **Show Original** (`⇧⌘O`) lets you compare your edit with the untouched shot.
- **Full undo/redo** covers every edit, including preset changes.
- **Clean export** at exact pixel sizes in sRGB, with transparency composited on white. The original's metadata, including GPS location, is never copied.
- **Imports** JPEG, PNG, HEIC, TIFF and any RAW format that macOS can decode. Large photos get a fast preview proxy, while export always uses full resolution.

<table>
<tr>
<td width="50%"><img src="docs/images/crop.png" alt="Crop tool with rule-of-thirds grid on a desert photo"></td>
<td width="50%"><img src="docs/images/auto-straighten.jpg" alt="Night photo with a tilted horizon, before and after Auto Straighten (−6.0°)"><br><br><img src="docs/images/clone-stamp.jpg" alt="A sailboat removed from a lake with two clone stamps"></td>
</tr>
<tr>
<td align="center"><sub>Crop with composition grids</sub></td>
<td align="center"><sub>Auto Straighten and Clone Stamp</sub></td>
</tr>
</table>

<sub>The screenshots use synthetic landscapes generated for this README.</sub>

## How it works

1. Open photos with `⌘O` or drop files or a folder onto the window.
2. Choose a platform and destination in the sidebar.
3. Drag to frame and pinch or use the slider to zoom. Press **Auto Straighten** (`⌘L`) or level by hand, then switch to **Crop** (`⌘2`) for grids and handles.
4. For small distractions, open **Tools** (`⌘3`) and turn on the **Clone Tool**. Click a source, then click the area to cover. `⌥`-click picks a new source.
5. Export with `⇧⌘E`, or the whole set with **Export All** (`⌥⇧⌘E`).

| Shortcut | Action |
| --- | --- |
| `⌘Z` / `⇧⌘Z` | Undo / Redo |
| `⌘←` / `⌘→` | Previous / next photo |
| `P` / `X` / `U` | Like / Dislike / clear rating (`⇧P`, `⇧X` also move to the next photo) |
| `⇧⌘O` | Show Original |
| `⌘1` `⌘2` `⌘3` | Composition / Crop / Tools |

Edits live in memory while the app is open, so export before you quit. SocialFrame asks before discarding photos that have unexported changes.

## Honest limits

- Preset sizes are **practical targets**, not guarantees: social networks can still resize, recompress or crop what you upload. Sources and dates are listed in [docs/preset-e-fonti.md](docs/preset-e-fonti.md).
- JPEG is lossy. Resizing and color conversion change pixels.
- Story, Reel and Shorts presets produce still images, not video.
- Input limits are 512 MB and 120 megapixels. Output is capped at 40 megapixels. Not every RAW format is guaranteed, and multi-page or animated files use their first frame.
- Release 0.1.0 has been tested on macOS 27 only. Launching on Intel Macs, under Rosetta and on macOS 14 is still unverified.

## Build from source

You need Xcode 16 or later, or the Command Line Tools with Swift 6 and the macOS SDK. There are no third-party dependencies.

```sh
swift test --enable-code-coverage   # full test suite
./scripts/build-app.sh              # release build → .build/SocialFrame.app
open .build/SocialFrame.app
```

You can also open `SocialFrame.xcodeproj` in Xcode and press Run (`⌘U` runs the tests). Local builds are ad-hoc signed. [docs/rilascio.md](docs/rilascio.md) describes how the notarized DMG is produced.

**Architecture:** `Sources/SocialCore` is a UI-free image engine built on ImageIO, Core Image and Vision. Preview and export share a single geometry path. `Sources/SocialFrame` holds the SwiftUI app. GitHub Actions runs the tests and builds the app on every push and pull request.

## Documentation

The project documentation is in Italian:

- [Product requirements](docs/requisiti-prodotto.md)
- [Architecture decision records](docs/adr.md)
- [Presets and official sources](docs/preset-e-fonti.md)
- [Test scenarios](docs/scenari-test.md) and [verification log](docs/verifica.md)
- [Localization](docs/localizzazione.md) · [CI](docs/ci.md) · [Release process](docs/rilascio.md)

## Contributing

Issues and pull requests are welcome. Please read [AGENTS.md](AGENTS.md) for the contribution rules: originals stay untouched, preview and export share the same geometry, every edit can be undone, and the app stays offline with no telemetry.

## License

SocialFrame is released under the [MIT License](LICENSE). Copyright (c) 2026 Gabriele Rizzo.
