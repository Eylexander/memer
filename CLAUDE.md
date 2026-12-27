# CLAUDE.md

Memer: a meme maker for Android (Flutter, plus one Kotlin file), the user's own take on **Mematic** without its
subscription: every font, color and collage free, no watermark. Offline, no network permission. French on a French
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

The AVD `Medium_Phone_API_36.0` has a full data partition (2026-12-27): the debug APK doesn't fit until an app is
removed from it.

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
| `store.dart` | `Phone` (the Kotlin channel), `Template` and the paintings, `Store` (memes, templates, favorites on disk) |
| `editor.dart` | The editor: undo, gestures, handles, color picking, typing, export |
| `tray.dart` | The editor's tools and their panels, depending on the selection |
| `ui.dart` | Theme, previews, style sketches, template grid, picture source sheet |
| `examples.dart` | The finished memes that present the styles on the home screen |
| `main.dart` | Home: Create, Templates, My memes; pictures received from other apps |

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

- The home screen presents each style as a finished meme made of an old painting. Built-in pictures must be free:
  public domain paintings only, no film stills or photos of the usual memes.
- Colors: ultramarine `#2A3FBF` and lead yellow `#F2C53D`, the pigments of Vermeer's Girl with a Pearl Earring.
  In sketches (style icons, launcher icon) **blue is a picture, yellow is a text**. Everything around is neutral grey,
  or it would change how the pictures' colors look.
- Archivo for the UI, Archivo Wide only for page titles. `fontFamily: 'Anton'` stands in for Impact, which isn't free.
- `defaultFocusHighlightEnabled=false` in `styles.xml`: otherwise Android veils the whole app in grey once a physical
  keyboard is used (Pangea's "Emulator gotcha" is most likely this).

## Left out on purpose

GIF and video (needs a media pipeline), online templates, ready-made stickers, brush.
