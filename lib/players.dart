import 'package:flutter/foundation.dart';

import 'meme.dart';
import 'store.dart';

typedef Playing = ({String path, int texture, int turns});

/// The videos that play in the editor, by cell. The still picture stays until its video is ready, or if it can't play.
class Players {
  Players(this._changed);
  final VoidCallback _changed;
  final Map<int, Playing> live = {};
  Meme? _meme;
  Future<void> _work = Future.value();

  /// Starts, adjusts or stops what [meme] needs; null stops everything. One call at a time, in order.
  Future<void> show(Meme? meme) {
    _meme = meme;
    return _work = _work.then((_) => _sync()).catchError((Object e) => debugPrint('Video: $e'));
  }

  Future<void> _sync() async {
    final meme = _meme;
    for (final MapEntry(key: cell, value: playing) in [...live.entries]) {
      if (meme != null && meme.moving.contains(cell) && meme.shot(cell)!.path == playing.path) continue;
      live.remove(cell);
      _changed();
      await Phone.stop(playing.texture);
    }
    if (meme == null) return;
    for (final cell in meme.moving) {
      final shot = meme.shot(cell);
      if (shot == null) continue;
      if (live[cell] == null) {
        try {
          final (texture, turns) = await Phone.play(shot.path);
          live[cell] = (path: shot.path, texture: texture, turns: turns);
          _changed();
        } catch (_) {
          continue;
        }
      }
      await Phone.tune(live[cell]!.texture, shot, sound: cell == meme.heard);
    }
  }
}
