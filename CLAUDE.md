# CLAUDE.md

Memer: a meme maker for Android (Flutter, plus a little Kotlin), the user's own take on **Mematic** without its
subscription: every font, color and collage free, no watermark, GIFs and videos too. Online only for templates. French on a French
phone, English otherwise (`tr()` in `lib/meme.dart`).

## Toolchain

Same as Sablier, Pangea and LLLearner: Flutter 3.47.7 (`~/SDKs/flutter-3.47.7`), Android SDK in
`%LOCALAPPDATA%/Android/Sdk`, Android Studio's JDK:

```sh
export PATH=~/SDKs/flutter-3.47.7/bin:$LOCALAPPDATA/Android/Sdk/platform-tools:$PATH \
  ANDROID_HOME=$LOCALAPPDATA/Android/Sdk JAVA_HOME="$LOCALAPPDATA/Programs/Android Studio/jbr"
flutter analyze && flutter test                              # test/memer_test.dart
dart format -l 120 lib test                                  # 120-col lines
flutter build apk --debug --target-platform android-x64      # emulator; package com.eylexander.memer.debug
flutter build apk --release --target-platform android-arm64
```

## Releasing (same scheme as the other apps of `../fdroid`)

- Package `com.eylexander.memer`, listing in `../fdroid/metadata/com.eylexander.memer/{en-US,fr-FR}/`. Push a `v*` tag:
  `.github/workflows/release.yml` calls the shared `Eylexander/fdroid/.github/workflows/flutter-apk.yml` (versionCode =
  run number, so keep the file's name). It needs the `RELEASE_KEYSTORE_BASE64` / `RELEASE_KEYSTORE_PASS` secrets.
- Release key: `.secrets/` (git-ignored), the key shared by all the apps, SHA-256 `db171ead…`. Never regenerate it.
  Without it, local release builds are signed with the debug key: don't install those on a phone that will get updates.
- Keep `version:` in pubspec.yaml in step with the tag.
- Launcher icon: adaptive vector only (`res/drawable/ic_launcher_*.xml`), same paths in `tool/icon.svg` for the store
  PNG (render with the `@resvg/resvg-js` npm package).

## Architecture (`lib/`)

| File | Role |
| --- | --- |
| `meme.dart` | The document: `Meme` (style, `Shot` per cell, `Layer`s: texts and stickers), JSON, `Style` and the `styles` list, `Plan` (all the layout) |
| `render.dart` | `paintMeme` (the only drawing code), filters, picture decoding, `renderMeme` (export) |
| `online.dart` | The memes (Imgflip's and Memegen's lists), downloaded once and kept in `files/online`; the photo search (Openverse) |
| `photos.dart` | The photos found online, below the templates found |
| `players.dart` | The videos playing in the editor |
| `store.dart` | `Phone` (the Kotlin channel), `Template` and the paintings, `Store` (memes, templates, favorites on disk) |
| `editor.dart` | The editor: undo, gestures, handles, color picking, typing, export |
| `tray.dart` | The editor's tools and their panels, depending on the selection |
| `ui.dart` | Theme, previews, style sketches, template grid, picture source sheet |
| `examples.dart` | The finished memes that present the styles on the home screen |
| `main.dart` | Home: Create, Templates, My memes; pictures received from other apps |

Kotlin: `MainActivity` (pick, import, save, share), `Player` (editor playback), `Video.kt` (export), `Gif.kt` (GIF writer).

- **Everything that moves is an MP4**: a GIF becomes one on import (`gifToVideo`). Next to `x.mp4` is `x.mp4.jpg`, its
  still picture, which `decode` and `thumb` use everywhere it doesn't play. Without `video` (stickers), a GIF stays a
  picture and keeps its transparency.
- **Videos show through holes**: `paintMeme(holes:)` leaves their cells transparent. The editor puts Flutter textures
  behind the page, the export draws the same page over the decoded pictures with OpenGL (`renderMoving` →
  `exportVideo`). Both use `shownAt` and the same color matrices, keep them so.
- One video is heard at most (`Meme.heard`). The longest gives the length, the others loop. No media library: the
  platform's MediaCodec does everything.
- Never flush a `MediaCodec` before its first output (it forgets its setup data and hangs), and a method channel can't
  answer `Unit`.
- An online template's path is its `https://` address, in memes too: `Online.fetch` gives the kept file.
- A photo found online is imported like one from the gallery: its path is a file. Tried and dropped (2026-12-27):
  Commons search (too busy most of the time), the Art Institute of Chicago (403 to apps), Imgflip's search (paid, don't
  scrape it). Openverse allows 10 searches a day per IP without a key: test with few of them.
- **One page, one painter**: a page is 1000 units wide, `Plan` computes every rectangle in these units, and
  `paintMeme` draws it for the editor, the previews, the thumbnails and the exported file. Never lay a meme out with
  widgets, the export would drift from the screen.
- `Plan(editing: true)` shows hints for empty texts and grey empty cells. Without it they take no room: an unwritten
  caption band disappears from the export.
- A layer's `y` is relative to the picture area (not the page) so a growing caption band doesn't move the others.
  `anchor` makes top texts grow downward and bottom ones upward; resizing or turning a text resets it to its middle.
- `Meme.restyle` keeps words by `role` (their rank in the style). A style with fewer texts joins the last ones; styles
  without texts keep them as free layers. Extra pictures stay in `shots`, hidden, and come back with more cells.
- Undo: JSON snapshots, `preview()` while dragging then `commit()`, which also saves. The thumbnail is only drawn when
  leaving the editor; a meme without one is drawn from its JSON.
- Pictures are copied into `files/photos` on import (upright, 2048 px at most, by `ImageDecoder`), so memes outlive the
  original. `Store.load` deletes the unused ones, and **skips that if any file couldn't be read**.
- Export: raw pixels go to Kotlin, which writes the JPEG (`dart:ui` only encodes PNG, slow and heavy for photos). The
  width is the one where the sharpest picture keeps its pixels, 1080 to 2560.
- `MainActivity` is `singleTask`: a picture shared while the app is open must not start a second engine writing the
  same files. It only accepts `content://` addresses.

## Design

- The home screen presents each style as a finished meme: a famous one (`famous`) once downloaded, one made of an old
  painting (`examples`) before that. Pictures in the repo must be free: public domain paintings only. The usual memes are
  film stills and photos under copyright, so they are downloaded and never shipped.
- Colors: ultramarine `#2A3FBF` and lead yellow `#F2C53D`, the pigments of Vermeer's Girl with a Pearl Earring.
  In sketches (style icons, launcher icon) **blue is a picture, yellow is a text**. Everything around is neutral grey,
  or it would change how the pictures' colors look.
- Archivo for the UI, Archivo Wide only for page titles. `fontFamily: 'Anton'` stands in for Impact, which isn't free.
- `defaultFocusHighlightEnabled=false` in `styles.xml`: otherwise Android veils the whole app in grey once a physical
  keyboard is used (Pangea's "Emulator gotcha" is most likely this).

- Screenshots (`docs/screenshots`) follow the same rule: paintings only, so take them offline on a fresh install.

## Left out on purpose

GIF and meme search on KLIPY or Giphy (they need an API key), moving stickers, mixing several sounds, ready-made stickers, brush.
