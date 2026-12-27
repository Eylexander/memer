import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'meme.dart';

/// Lists of memes, asked without a key or an account: the 100 people caption the most on Imgflip, then Memegen's.
const _lists = {
  'memes.json': 'https://api.imgflip.com/get_memes',
  'memegen.json': 'https://api.memegen.link/templates/',
};

/// Photos anyone may modify, from Flickr, Wikimedia Commons, museums… Without a key, 10 searches a day per connection
/// (each page is one).
const _photos = 'https://api.openverse.org/v1/images/?license=cc0,pdm,by,by-sa&page_size=20';

/// [also] helps to find it: what the meme is also known for.
typedef OnlineMeme = ({String url, String name, String also});

/// [credit] is its author and license.
typedef Photo = ({String title, String credit, String url, String thumb});

/// The site doesn't answer anymore today.
class Exhausted implements Exception {}

/// Pictures that live online (`https://…` paths). Each is downloaded once, then kept: a meme made with it still opens
/// offline.
class Online {
  static late Directory _dir;
  static final Map<String, Future<File>> _coming = {};

  static Future<void> open(String path) async => _dir = await Directory('$path/online').create(recursive: true);

  static bool has(String path) => path.startsWith('https://');

  /// Where the picture at [url] is kept. The name comes from the network: it must not lead anywhere else.
  static File file(String url) {
    final address = Uri.parse(url), name = address.pathSegments.lastOrNull ?? '';
    if (!RegExp(r'^[\w-]+\.\w+$').hasMatch(name)) throw FormatException('Unexpected address', url);
    // Two sites may use the same name.
    return File('${_dir.path}/${address.host == 'i.imgflip.com' ? '' : '${address.host}-'}$name');
  }

  static Future<File> fetch(String url) => _coming[url] ??= () async {
    try {
      final kept = file(url);
      if (!await kept.exists()) await _download(url, kept);
      return kept;
    } finally {
      _coming.remove(url)?.ignore();
    }
  }();

  static Future<T> _get<T>(String url, Future<T> Function(Stream<List<int>> body) read) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final response = await (await client.getUrl(Uri.parse(url))).close();
      if (response.statusCode == HttpStatus.tooManyRequests) throw Exhausted();
      if (response.statusCode != 200) throw HttpException('Status ${response.statusCode}', uri: Uri.parse(url));
      return await read(response.timeout(const Duration(seconds: 20)));
    } finally {
      client.close(force: true);
    }
  }

  static Future<void> _download(String url, File to) => _get(url, (body) async {
    // Written aside then renamed, so that a cut connection never leaves half a picture.
    final draft = File('${to.path}.tmp');
    await body.cast<List<int>>().pipe(draft.openWrite());
    await draft.rename(to.path);
  });

  /// The memes of both lists: those kept from last time, or [fresh] ones. A site that is down leaves the other's.
  static Future<List<OnlineMeme>> memes({bool fresh = false}) async {
    Object? failure;
    final found = <String, OnlineMeme>{};
    for (final MapEntry(key: name, value: url) in _lists.entries) {
      final kept = File('${_dir.path}/$name');
      try {
        if (fresh) await _download(url, kept);
      } catch (e) {
        failure = e;
      }
      if (!await kept.exists()) continue;
      final json = jsonDecode(await kept.readAsString());
      for (final meme in (json is Map ? json['data']['memes'] : json) as List) {
        final url = (meme['url'] ?? meme['blank']) as String, name = (meme['name'] as String).trim();
        if (!has(url)) continue;
        // The same meme often is in both lists.
        found.putIfAbsent(
          name.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), ''),
          () => (url: url, name: name, also: ((meme['keywords'] ?? const []) as List).join(' ')),
        );
      }
    }
    if (found.isEmpty && failure != null) throw failure;
    return [...found.values];
  }

  /// The pages already found, not to spend another search on them.
  @visibleForTesting
  static final Map<(String, int), List<Photo>> found = {};

  /// Searches [page] (from 1) of the free photos.
  static Future<List<Photo>> photos(String query, int page) async {
    final url = '$_photos&page=$page&q=${Uri.encodeQueryComponent(query)}';
    return found[(query, page)] ??= readPhotos(await _get(url, (body) => utf8.decodeStream(body)));
  }

  static List<Photo> readPhotos(String json) => [
    for (final photo in jsonDecode(json)['results'] as List)
      if (photo case {'url': final String url, 'thumbnail': final String thumb} when has(url) && has(thumb))
        (
          title: photo['title'] as String? ?? '',
          credit: [
            switch (photo['license']) {
              'pdm' || 'cc0' => tr('free of rights', 'libre de droits'),
              final license => 'CC ${'$license'.toUpperCase()}',
            },
            ?photo['creator'] as String?,
          ].join(', '),
          url: url,
          thumb: thumb,
        ),
  ];

  /// Downloads the photo at [url] into a file of its own, for Kotlin to import.
  static Future<File> take(String url) async {
    final file = File('${_dir.path}/photo');
    await _download(url, file);
    return file;
  }
}

class OnlineImage extends ImageProvider<OnlineImage> {
  const OnlineImage(this.url);
  final String url;

  @override
  Future<OnlineImage> obtainKey(ImageConfiguration configuration) => Future.value(this);

  @override
  ImageStreamCompleter loadImage(OnlineImage key, ImageDecoderCallback decode) => MultiFrameImageStreamCompleter(
    codec: () async {
      final kept = await Online.fetch(url);
      return decode(await ui.ImmutableBuffer.fromFilePath(kept.path));
    }(),
    scale: 1,
  );

  @override
  bool operator ==(Object other) => other is OnlineImage && other.url == url;
  @override
  int get hashCode => url.hashCode;
}
