<p align="center"><img src="Branding/icon-1024.png" width="128" alt="Denoback icon"></p>

# Denoback

Live wallpapers for macOS: videos, images and your own animated scenes on the desktop, controlled from the menu bar.

**Website & download:** https://soup-97.github.io/Denoback/

## Features

**Main window** (menu bar → “Settings…”, or click the app icon):

- **Displays** – arranged like in System Settings. Same wallpaper on all displays or one per display. Each wallpaper has a display mode:
  - *Still* – a still image that uses almost no energy (videos show their first frame)
  - *Animated* – the video or scene plays in a loop
  - *Interactive* – moves slightly with the mouse (parallax); scenes react to the pointer
- **Library** – thumbnails, drag in files or folders, click to set the wallpaper for the selected display
- **Editor** (“Create” in the library, ⌘N) – build wallpapers from layers:
  - *Effects*: aurora, fog, waves, light rays, color flow, neon grid, lightning, film grain, vignette
  - *Particles*: snow, rain, stars, fireflies, bubbles, embers, petals, leaves, confetti, dust, shooting stars, warp, fireworks
  - *Images* with blur, saturation and brightness, *text* with a live clock, date and glow, and soft *lights*

  Every layer can move (float, pulse, spin, drift, flicker, sway, orbit, bounce, fade, zoom, shake) and react to the
  mouse (depth, follow, avoid, tilt in 3D, grow, light up). Twelve templates to start from and a live preview in all
  three modes. Scenes are saved as a `Name.denoback` package (`scene.json` + images + `preview.jpg`) in
  `~/Library/Application Support/Denoback/Scenes`.
- **Discover** – browse wallpapers from others (New, Popular, Favorites), filter by category
  (Still, Animated, Interactive), topic, color and resolution, download and use them with one click
- **Playback** – always or only when the desktop is visible, only on power adapter, sound, status
- **Performance** – measures what the current wallpaper costs in CPU, GPU, power and battery life. Denoback pauses and
  resumes it several times and compares, so the work macOS does to draw it is included
- **Lock Screen** – a still of the desktop or a custom image
- **Account** – sign in or register, add a profile picture, manage your uploads
- **General** – open at login

**Share** (in Discover or Account) uploads a wallpaper from your library to the community.

**Menu bar:** left-click the icon for the quick panel (preview, display picker, mode, recent wallpapers, pause, sound,
“only when visible” and “only on power”). Right-click shows the classic menu.

Playback also pauses automatically during sleep and while the screen is locked.

## Install

Download `Denoback.dmg` from the [latest release](https://github.com/Soup-97/Denoback/releases/latest), open it and
drag Denoback onto the Applications folder. The app is not notarized yet, so on first launch right-click it and
choose **Open** (or allow it under System Settings → Privacy & Security).

Requires macOS 14 or later.

## Community server

The server lives in [`server/`](server/README.md) (PocketBase) and can be self-hosted, for example with Coolify.
The app contains no credentials. The server address is baked in at build time and can’t be changed in the app:
`DENOBACK_SERVER_URL=https://denoback.example.com ./scripts/build-app.sh`. If you host your own server, build with your
own address. Without an address the community features are hidden. For development you can pass it as a launch argument:
`open build.noindex/Denoback.app --args -DenobackServerURL http://127.0.0.1:8090`. The sign-in token is stored in the macOS Keychain.

## Build

```bash
./scripts/build-app.sh
open build.noindex/Denoback.app
```

Requires Xcode or the Command Line Tools (Swift 6) and macOS 14+.

Release build for the download (creates `Denoback.dmg` and `Denoback.zip` in `build.noindex/`):

```bash
DENOBACK_SERVER_URL=https://your-server ./scripts/package-release.sh
```

Open a page directly: `open build.noindex/Denoback.app --args -DenobackOpenPage playback`
(`screens`, `library`, `discover`, `account`, `playback`, `lockScreen`, `general`, `editor`, `quick` for the quick panel,
`menu` for the right-click menu)

Icons and logos are generated from SVG: `Branding/make-icons.sh`.

## Project layout

| File | Purpose |
| --- | --- |
| `AppDelegate.swift` | Menu bar icon and menus |
| `AppModel.swift` | UI state and actions |
| `MainWindow.swift` | Main window with sidebar and pages (SwiftUI) |
| `Design.swift` | Shared glass design components |
| `LibraryView.swift` | Library page |
| `QuickPanel.swift` | Quick panel in the menu bar |
| `Scene.swift` | Scene format, packages and templates |
| `SceneRenderer.swift` | Draws scenes with Core Animation |
| `SceneEditor.swift` | The wallpaper editor |
| `PocketBase.swift` | Server client and Keychain |
| `Community.swift` | Account, gallery, favorites, downloads and uploads |
| `CommunityViews.swift` | Discover, Account and upload sheets |
| `Thumbnails.swift` | Thumbnails via Quick Look |
| `WallpaperManager.swift` | Display → wallpaper mapping, playback rules, lock screen, parallax |
| `WallpaperWindow.swift` | Desktop-level window for videos, images and scenes |
| `Settings.swift` | Settings (stored in UserDefaults) |
| `PowerMonitor.swift` | Detects battery power |

## License

Copyright (C) 2026 Soup-97

Denoback is free software: you can redistribute it and/or modify it under the terms of the
[GNU General Public License v3.0](LICENSE) as published by the Free Software Foundation. Anyone who distributes a
modified version must publish its source code under the same license.

The community server uses [PocketBase](https://pocketbase.io), which is MIT licensed.
