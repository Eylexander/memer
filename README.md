# Memer

A meme maker for Android. I liked Mematic but not its subscription, so this one has everything unlocked: every
style, font and color, no watermark, no ads, no account.

<p>
  <img src="docs/screenshots/1-home.png" width="30%" alt="Home: every style, shown as a finished meme">
  <img src="docs/screenshots/2-editor.png" width="30%" alt="Editor: a text being recolored">
  <img src="docs/screenshots/3-templates.png" width="30%" alt="Templates">
</p>

## Features

- **Styles**: top and bottom text, caption above, "this, not that", versus, poster, step by step, blank page, and 13
  collages. You can switch style at any time, your pictures and words follow.
- **Text**: 11 fonts, any color (mixed, or picked from the picture), outline, label. Drag, resize and turn it with
  your fingers.
- **Pictures**: gallery, camera, or shared from another app. Zoom, mirror, filters (yes, deep fried), stickers from
  your own photos.
- **GIFs and videos**: in any style or collage, with several playing at once. Trim them, choose which one is heard, then
  save an MP4 or a GIF.
- **Templates**: about 280 memes, downloaded from [Imgflip](https://imgflip.com) and
  [Memegen](https://memegen.link), and 22 famous paintings. Add your own pictures and mark favorites.
- **Search**: by name or keyword among the memes, then among free photos online with
  [Openverse](https://openverse.org) (10 searches a day, in English for best results). The author and license are under
  each photo.
- **My memes**: everything you make is kept and stays editable. Memes are saved in Pictures/Memer.

In French on a French phone, in English otherwise.

## Install

Android 10 or later, 64-bit ARM: from [my F-Droid repo](https://eylexander.github.io/fdroid/) (add it to F-Droid,
Droid-ify or Neo Store to get updates), or the APK from the [releases](https://github.com/Eylexander/memer/releases).

## Privacy

The internet is only used to download the memes and to search for photos, when you ask for it. The sites above see these
requests, and the words you search, like any website would. Everything else works offline. Your pictures and videos never leave the phone unless you share them.

## Build

With Flutter 3.47.7 and the Android SDK:

```sh
flutter test
flutter build apk --debug
```

There is nothing to configure: without the release key, release builds are signed with your debug key. How the code is
organized is in [CLAUDE.md](CLAUDE.md).

## License

The code is under the [MIT license](LICENSE). The rest isn't mine:

- Fonts: SIL Open Font License or Apache 2.0, see `assets/fonts`.
- Paintings: public domain, files from [Wikimedia Commons](https://commons.wikimedia.org).
- Memes: they belong to their authors, and are neither in this repo nor in the APK.

Memer has no link with Mematic, Imgflip, Memegen or Openverse.
