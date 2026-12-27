import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

import 'examples.dart';
import 'meme.dart';
import 'online.dart';
import 'render.dart';

/// The Kotlin side (MainActivity.kt).
class Phone {
  static const channel = MethodChannel('memer/app');

  /// How far the video being written is, from 0 to 1.
  static final progress = ValueNotifier<double>(0);

  /// With [video], also offers videos and keeps GIFs moving.
  static Future<List<String>> pick({int max = 1, bool video = true}) async =>
      await channel.invokeListMethod<String>('pick', {'max': max, 'video': video}) ?? [];

  /// Moves a downloaded picture among the app's, made upright and not too big. Returns where.
  static Future<String> import(String path) async => (await channel.invokeMethod<String>('import', path))!;
  static Future<List<String>> camera() async => await channel.invokeListMethod<String>('camera') ?? [];
  static Future<List<String>> takeShared() async => await channel.invokeListMethod<String>('takeShared') ?? [];
  static Future<String> version() async => await channel.invokeMethod<String>('version') ?? '';
  static Future<void> share(String path) => channel.invokeMethod('share', path);

  /// Length (ms) and sound of a video.
  static Future<(int, bool)> describe(String path) async {
    final about = (await channel.invokeMapMethod<String, Object>('describe', path))!;
    return (about['length']! as int, about['sound']! as bool);
  }

  /// Writes [meme], which has videos, as an MP4 or a [gif]. Returns where, or null when [cancel] stopped it.
  static Future<String?> exportVideo(Meme meme, {required bool gif, bool gallery = false}) async {
    progress.value = 0;
    final (page, clips) = await renderMoving(meme, gif: gif);
    try {
      return await channel.invokeMethod<String>('exportVideo', {
        'pixels': (await page.toByteData())!.buffer.asUint8List(), 'width': page.width, 'height': page.height, //
        'clips': clips, 'sound': meme.heard == null ? null : meme.moving.indexOf(meme.heard!),
        'gif': gif, 'gallery': gallery,
      });
    } finally {
      page.dispose();
    }
  }

  /// Starts a video in the editor: the texture that shows it, and the quarter turns this one needs.
  static Future<(int, int)> play(String path) async {
    final player = (await channel.invokeMapMethod<String, Object>('play', path))!;
    return (player['id']! as int, player['turns']! as int);
  }

  static Future<void> tune(int id, Shot shot, {required bool sound}) =>
      channel.invokeMethod('tune', {'id': id, 'from': shot.from, 'to': shot.to, 'sound': sound});

  /// Stops on the picture seen at [time] (ms), until [resume].
  static Future<void> seek(int id, int time) => channel.invokeMethod('seek', {'id': id, 'time': time});
  static Future<void> resume(int id) => channel.invokeMethod('resume', {'id': id});
  static Future<void> stop(int id) => channel.invokeMethod('stop', {'id': id});

  static Future<void> cancel() => channel.invokeMethod('cancel');

  /// Writes [image] as a JPEG: in the gallery, at [path], or else in a file made to be shared. Returns where.
  static Future<String> export(ui.Image image, {bool gallery = false, String? path}) async {
    final pixels = (await image.toByteData())!.buffer.asUint8List();
    final written = await channel.invokeMethod<String>('export', {
      'pixels': pixels, 'width': image.width, 'height': image.height, 'gallery': gallery, 'path': path, //
    });
    return written!;
  }
}

/// A picture to start from ([by] is only used to find it): a popular meme found online, a painting that comes with the app, or one the user kept.
class Template {
  const Template(this.path, this.name, {this.by = ''});
  final String path, name, by;
  bool get own => !path.startsWith('assets/') && !Online.has(path);
  bool matches(String query) => _plain('$name $by').contains(_plain(query.trim()));

  static String _plain(String s) {
    const from = 'àâäéèêëîïôöùûüç', to = 'aaaeeeeiioouuuc';
    return s.toLowerCase().split('').map((c) => from.contains(c) ? to[from.indexOf(c)] : c).join();
  }
}

String _art(String id) => 'assets/art/$id.jpg';

/// All in the public domain: their painters died more than 70 years ago (files from Wikimedia Commons).
final List<Template> paintings = [
  Template(_art('ducreux'), tr('The mocker', 'Le moqueur'), by: 'Joseph Ducreux'),
  Template(_art('desperate'), tr('The desperate man', 'Le désespéré'), by: 'Gustave Courbet'),
  Template(_art('scream'), tr('The scream', 'Le cri'), by: 'Edvard Munch'),
  Template(_art('yawn'), tr('The yawn', 'Le bâilleur'), by: 'Joseph Ducreux'),
  Template(_art('pearl'), tr('Girl with a pearl earring', 'La jeune fille à la perle'), by: 'Johannes Vermeer'),
  Template(_art('duchess'), tr('The ugly duchess', 'La duchesse laide'), by: 'Quentin Matsys'),
  Template(_art('poker'), tr('Dogs playing poker', 'Les chiens au poker'), by: 'C. M. Coolidge'),
  Template(_art('mona'), tr('Mona Lisa', 'La Joconde'), by: 'Leonardo da Vinci'),
  Template(_art('cavalier'), tr('The laughing cavalier', 'Le cavalier riant'), by: 'Frans Hals'),
  Template(_art('wanderer'), tr('Above the sea of fog', 'Au-dessus de la mer de nuages'), by: 'Caspar David Friedrich'),
  Template(_art('vertumnus'), tr('The vegetable emperor', "L'empereur en légumes"), by: 'Giuseppe Arcimboldo'),
  Template(_art('adam'), tr('The creation of Adam', "La création d'Adam"), by: 'Michelangelo'),
  Template(_art('june'), tr('Flaming June', 'Juin flamboyant'), by: 'Frederic Leighton'),
  Template(_art('napoleon'), tr('Napoleon crossing the Alps', 'Napoléon dans les Alpes'), by: 'Jacques-Louis David'),
  Template(_art('dragon'), tr('Saint George and the dragon', 'Saint Georges et le dragon'), by: 'Paolo Uccello'),
  Template(_art('whistler'), tr("Whistler's mother", 'La mère de Whistler'), by: 'James Whistler'),
  Template(_art('vangogh'), tr('Van Gogh, self-portrait', 'Van Gogh, autoportrait'), by: 'Vincent van Gogh'),
  Template(_art('liberty'), tr('Liberty leading the people', 'La liberté guidant le peuple'), by: 'Eugène Delacroix'),
  Template(_art('wave'), tr('The great wave', 'La grande vague'), by: 'Hokusai'),
  Template(_art('milkmaid'), tr('The milkmaid', 'La laitière'), by: 'Johannes Vermeer'),
  Template(_art('arnolfini'), tr('The Arnolfini couple', 'Les époux Arnolfini'), by: 'Jan van Eyck'),
  Template(_art('venus'), tr('The birth of Venus', 'La naissance de Vénus'), by: 'Sandro Botticelli'),
];

/// Replaced by each test: a new one for a new clock.
Store store = Store();

/// Memes (one JSON file each, with a thumbnail), kept templates and favorites, in the app's private files.
class Store extends ChangeNotifier {
  late Directory _dir;
  List<Meme> memes = [];
  List<Template> own = [];
  Set<String> favorites = {};

  /// The popular memes. Empty until the phone has been online once.
  List<Template> popular = [];

  /// The last try to reach them failed.
  bool offline = false;
  bool _presentable = false;

  /// The memes that present the styles: famous ones once downloaded, paintings before that.
  List<Meme> get presented => _presentable ? famous : examples;

  File _json(String id) => File('${_dir.path}/memes/$id.json');
  File thumbnail(Meme meme) => File('${_dir.path}/memes/${meme.id}.jpg');
  File get _library => File('${_dir.path}/library.json');

  /// Favorites first, then the user's own, the popular memes, and the paintings.
  List<Template> get templates {
    final all = [...own.reversed, ...popular, ...paintings];
    return [...all.where((t) => favorites.contains(t.path)), ...all.where((t) => !favorites.contains(t.path))];
  }

  Future<void> load(String path) async {
    _dir = Directory(path);
    await Directory('$path/memes').create(recursive: true);
    var intact = true;
    if (await _library.exists()) {
      try {
        final j = jsonDecode(await _library.readAsString());
        own = [for (final t in j['own'] as List) Template(t['path'], t['name'])];
        favorites = {...(j['favorites'] as List).cast<String>()};
      } catch (_) {
        intact = false;
      }
    }
    final found = <(DateTime, Meme)>[];
    await for (final file in Directory('$path/memes').list()) {
      if (file is! File || !file.path.endsWith('.json')) continue;
      try {
        found.add((await file.lastModified(), Meme.fromJson(jsonDecode(await file.readAsString()))));
      } catch (_) {
        intact = false;
      }
    }
    found.sort((a, b) => b.$1.compareTo(a.$1));
    memes = [for (final (_, meme) in found) meme];
    await Online.open(path);
    try {
      popular = _named(await Online.memes());
      _presentable = _pictures.every((url) => Online.file(url).existsSync());
    } catch (_) {
      // Downloaded again by [refresh].
    }
    // An unreadable file may still need its pictures: only clean up when everything was understood.
    if (intact) await _sweep();
    notifyListeners();
  }

  static Set<String> get _pictures => {for (final meme in famous) ...meme.paths};
  static List<Template> _named(List<OnlineMeme> memes) => [for (final m in memes) Template(m.url, m.name, by: m.also)];

  /// Looks online for today's popular memes. Without a connection, everything else keeps working.
  Future<void> refresh() async {
    try {
      popular = _named(await Online.memes(fresh: true));
      offline = false;
      notifyListeners();
      await Future.wait(_pictures.map(Online.fetch));
      _presentable = true;
    } catch (_) {
      offline = true;
    }
    notifyListeners();
  }

  /// Deletes the imported pictures nothing uses anymore.
  Future<void> _sweep() async {
    final photos = Directory('${_dir.path}/photos');
    if (!await photos.exists()) return;
    final used = {
      for (final path in [...memes.expand((m) => m.paths), ...own.map((t) => t.path)]) ...[path, still(path)],
    };
    await for (final file in photos.list()) {
      if (!used.contains(file.path)) await file.delete();
    }
  }

  /// Written aside then renamed, so that a crash never leaves half a file.
  Future<void> _write(File file, Object json) async {
    final draft = File('${file.path}.tmp');
    await draft.writeAsString(jsonEncode(json), flush: true);
    await draft.rename(file.path);
  }

  Future<void> _last = Future.value();

  /// One write at a time, in order. A failed one must not block the next.
  Future<void> _queue(Future<void> Function() work) {
    final done = _last.then((_) => work());
    _last = done.catchError((_) {});
    return done;
  }

  /// Keeps [meme] at the top of the list. [thumb] also redraws its thumbnail (when leaving the editor).
  Future<void> save(Meme meme, {bool thumb = false}) async {
    final json = meme.toJson();
    final copy = Meme.fromJson(jsonDecode(jsonEncode(json)));
    memes = [copy, ...memes.where((m) => m.id != meme.id)];
    await _queue(() => _write(_json(copy.id), json));
    if (thumb) {
      final image = await renderMeme(copy, width: 540);
      final file = thumbnail(copy);
      await Phone.export(image, path: file.path);
      image.dispose();
      await FileImage(file).evict();
    }
    notifyListeners();
  }

  Future<void> duplicate(Meme meme) =>
      save(Meme.fromJson(meme.toJson(), id: DateTime.now().microsecondsSinceEpoch.toRadixString(36)), thumb: true);

  Future<void> delete(Meme meme) async {
    memes = [...memes.where((m) => m.id != meme.id)];
    notifyListeners();
    await _queue(() async {
      for (final file in [_json(meme.id), thumbnail(meme)]) {
        if (await file.exists()) await file.delete();
      }
    });
  }

  Future<void> _saveLibrary() {
    notifyListeners();
    final json = {
      'own': [
        for (final t in own) {'path': t.path, 'name': t.name},
      ],
      'favorites': [...favorites],
    };
    return _queue(() => _write(_library, json));
  }

  Future<void> keep(String path, String name) {
    own = [...own.where((t) => t.path != path), Template(path, name)];
    return _saveLibrary();
  }

  Future<void> forget(Template template) {
    own = [...own.where((t) => t.path != template.path)];
    favorites.remove(template.path);
    return _saveLibrary();
  }

  Future<void> toggleFavorite(Template template) {
    if (!favorites.remove(template.path)) favorites.add(template.path);
    return _saveLibrary();
  }
}
