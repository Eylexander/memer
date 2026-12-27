import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// The 100 memes people caption the most on Imgflip: their names and addresses. No key, no account, nothing sent.
const _list = 'https://api.imgflip.com/get_memes';

/// Pictures that live online (`https://…` paths). Each is downloaded once, then kept: a meme made with it still opens
/// offline.
class Online {
  static late Directory _dir;
  static final Map<String, Future<File>> _coming = {};

  static Future<void> open(String path) async => _dir = await Directory('$path/online').create(recursive: true);

  static bool has(String path) => path.startsWith('https://');

  /// Where the picture at [url] is kept. The name comes from the network: it must not lead anywhere else.
  static File file(String url) {
    final name = Uri.parse(url).pathSegments.lastOrNull ?? '';
    if (!RegExp(r'^[\w-]+\.\w+$').hasMatch(name)) throw FormatException('Unexpected address', url);
    return File('${_dir.path}/$name');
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

  static Future<void> _download(String url, File to) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final response = await (await client.getUrl(Uri.parse(url))).close();
      if (response.statusCode != 200) throw HttpException('Status ${response.statusCode}', uri: Uri.parse(url));
      // Written aside then renamed, so that a cut connection never leaves half a picture.
      final draft = File('${to.path}.tmp');
      await response.timeout(const Duration(seconds: 20)).pipe(draft.openWrite());
      await draft.rename(to.path);
    } finally {
      client.close(force: true);
    }
  }

  /// The popular memes, as (address, name): the list kept from last time, or a [fresh] one.
  static Future<List<(String, String)>> memes({bool fresh = false}) async {
    final kept = File('${_dir.path}/memes.json');
    if (fresh) await _download(_list, kept);
    if (!await kept.exists()) return [];
    final json = jsonDecode(await kept.readAsString());
    return [
      for (final meme in json['data']['memes'] as List)
        if (has(meme['url'] as String)) (meme['url'] as String, (meme['name'] as String).trim()),
    ];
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
