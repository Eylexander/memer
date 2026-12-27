import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'meme.dart';
import 'players.dart';
import 'render.dart';
import 'store.dart';
import 'tray.dart';
import 'ui.dart';

/// Asks for a name and keeps the picture at [path] among the templates.
Future<void> keepTemplate(BuildContext context, String path) async {
  var name = '';
  final kept = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr('Keep as a template', 'Garder comme modèle')),
      content: TextField(
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        onChanged: (text) => name = text,
        onSubmitted: (_) => Navigator.pop(context, true),
        decoration: InputDecoration(labelText: tr('Name', 'Nom')),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel', 'Annuler'))),
        TextButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Keep', 'Garder'))),
      ],
    ),
  );
  if (!(kept ?? false)) return;
  await store.keep(path, name.trim().isEmpty ? tr('My template', 'Mon modèle') : name.trim());
  if (context.mounted) say(context, tr('Kept in your templates', 'Gardé dans tes modèles'));
}

Future<void> shareMeme(BuildContext context, Meme meme) => attempt(context, () async {
  final path = await exportMeme(context, meme);
  if (path != null) await Phone.share(path);
}, tr("The meme couldn't be shared.", "Le mème n'a pas pu être partagé."));

enum _Grip { none, move, scale, width, cell }

class Editor extends StatefulWidget {
  const Editor({super.key, required this.meme});
  final Meme meme;

  @override
  State<Editor> createState() => EditorState();
}

class EditorState extends State<Editor> {
  late Meme meme = widget.meme;
  final Pictures _pictures = {};
  late final Players _players = Players(() {
    if (mounted) setState(() {});
  });

  /// Snapshots of the meme for undo; [_now] is the current one.
  late final List<String> _history = [jsonEncode(meme.toJson())];
  int _now = 0;

  Layer? layer;
  int? cell;
  Panel? panel;

  /// Set while the next tap on the page picks a color.
  void Function(int color)? _picking;
  bool _typing = false, _busy = false;

  /// Worth keeping in "My memes": changed, saved or shared.
  bool _made = false;
  final _text = TextEditingController();
  final _focus = FocusNode();

  Shot? get shot => cell == null ? null : meme.shot(cell!);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _players.show(null);
    for (final picture in _pictures.values) {
      picture.dispose();
    }
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    unawaited(_players.show(meme));
    final loaded = await loadPictures(meme, known: _pictures);
    for (final MapEntry(key: path, value: picture) in loaded.entries) {
      // The page may have closed meanwhile, or another load may have brought the same picture.
      mounted && !_pictures.containsKey(path) ? _pictures[path] = picture : picture.dispose();
    }
    if (mounted) setState(() {});
  }

  /// Shows a change in progress (slider, drag) without recording it.
  void preview(VoidCallback change) => setState(change);

  /// Records the current state for undo and saves it.
  void commit([VoidCallback? change]) {
    if (change != null) setState(change);
    final json = jsonEncode(meme.toJson());
    if (json == _history[_now]) return;
    setState(() {
      _history
        ..removeRange(_now + 1, _history.length)
        ..add(json);
      _now++;
    });
    if (!_busy) _players.show(meme);
    _save();
  }

  Future<void> _save({bool thumb = false}) => attempt(
    context,
    () => store.save(meme, thumb: thumb),
    tr("The meme couldn't be saved.", "Le mème n'a pas pu être enregistré."),
  );

  void _travel(int step) {
    setState(() {
      _now += step;
      meme = Meme.fromJson(jsonDecode(_history[_now]));
      layer = null;
      cell = null;
      panel = null;
    });
    _load();
    _save();
  }

  /// Shows the picture of the selected video at [time] (ms), or plays it again.
  void scrub(int? time) {
    if (_players.live[cell]?.texture case final texture?) {
      time == null ? Phone.resume(texture) : Phone.seek(texture, time);
    }
  }

  void select({Layer? layer, int? cell}) => setState(() {
    if (layer != this.layer || cell != this.cell) panel = null;
    this.layer = layer;
    this.cell = cell;
  });

  void open(Panel? next) => setState(() => panel = panel == next ? null : next);

  void pickColor(void Function(int color) use) {
    setState(() => _picking = use);
    say(context, tr('Tap a color on the picture', "Touche une couleur sur l'image"));
  }

  // Adding things

  void addText() {
    final text = Layer(y: .5, width: 760, size: 90);
    setState(() => meme.layers.add(text));
    write(text);
  }

  void write(Layer text) {
    select(layer: text);
    _text.value = TextEditingValue(
      text: text.text,
      selection: TextSelection.collapsed(offset: text.text.length),
    );
    setState(() => _typing = true);
    _focus.requestFocus();
  }

  void doneWriting() {
    if (!_typing) return;
    _focus.unfocus();
    setState(() {
      _typing = false;
      // A text the user added and left empty has no hint to show: nothing would remain to tap.
      if (layer case final text? when text.role < 0 && text.text.trim().isEmpty) {
        meme.layers.remove(text);
        layer = null;
      }
    });
    commit();
  }

  Future<void> addSticker() async {
    final paths = await choosePictures(context, video: false);
    if (paths.isEmpty || !mounted) return;
    final shot = await attempt(context, () => shotFor(paths.first), unreadable);
    if (shot == null || !mounted) return;
    final sticker = Layer(path: shot.path, aspect: shot.aspect, width: math.min(500, 500 * shot.aspect));
    setState(() => meme.layers.add(sticker));
    select(layer: sticker);
    commit();
    await _load();
  }

  /// Fills [first], then the other empty cells when several pictures were chosen.
  Future<void> fill(int first) async {
    final count = meme.style.cells.length;
    final free = [
      first,
      for (var i = 0; i < count; i++)
        if (i != first && meme.shot(i) == null) i,
    ];
    final paths = await choosePictures(context, max: free.length);
    if (paths.isEmpty || !mounted) return;
    final shots = await attempt(context, () => Future.wait(paths.map(shotFor)), unreadable);
    if (shots == null || !mounted) return;
    for (final (i, shot) in shots.take(free.length).indexed) {
      meme.put(free[i], shot);
    }
    commit();
    await _load();
  }

  void removeLayer() {
    final gone = layer;
    if (gone == null) return;
    select();
    commit(() => meme.layers.remove(gone));
  }

  void duplicateLayer() {
    final copy = layer!.copy()
      ..role = -1
      ..band = Band.none
      ..x = (layer!.x + .05).clamp(0, 1)
      ..y = (layer!.y + .05).clamp(0, 1);
    setState(() => meme.layers.add(copy));
    select(layer: copy);
    commit();
  }

  void raiseLayer() => commit(() {
    final moved = layer!, top = meme.layers.last == moved;
    meme.layers.remove(moved);
    // Already on top: send it to the back.
    top ? meme.layers.insert(0, moved) : meme.layers.add(moved);
  });

  // Exporting

  Future<void> _export(Future<void> Function() work) async {
    doneWriting();
    if (_busy) return;
    setState(() => _busy = _made = true);
    // Phones only read a few videos at once: leave them to the export.
    await _players.show(null);
    await work();
    if (!mounted) return;
    setState(() => _busy = false);
    await _players.show(meme);
  }

  Future<void> _toGallery() => _export(() async {
    final saved = await attempt(
      context,
      () => exportMeme(context, meme, gallery: true),
      tr(
        "The meme couldn't be saved. Is the phone full?",
        "Le mème n'a pas pu être enregistré. Le téléphone est plein ?",
      ),
    );
    if (saved == null || !mounted) return;
    say(
      context,
      tr('Saved in Pictures/Memer', 'Enregistré dans Images/Memer'),
      action: tr('Share', 'Partager'),
      onAction: () => _export(() => shareMeme(context, meme)),
    );
  });

  void _leave(bool popped, Object? _) {
    if (!popped) return _typing ? doneWriting() : select();
    if (_made || _history.length > 1) {
      unawaited(store.save(meme, thumb: true).catchError((Object e) => debugPrint('Meme not saved: $e')));
    }
  }

  // Touching the page

  Plan? _plan;
  Offset _origin = Offset.zero;
  double _scale = 1;
  _Grip _grip = _Grip.none;
  Offset _from = Offset.zero, _center = Offset.zero;
  Layer? _layerFrom;
  Shot? _shotFrom;
  bool _guideX = false, _guideY = false, _guideTurn = false;

  Offset _toPage(Offset local) => (local - _origin) / _scale;

  /// The selection's handles, on screen: delete (top left), turn and resize (bottom right), width (top right).
  (Offset delete, Offset scale, Offset? width)? get _handles {
    final block = _plan?.of(layer);
    if (block == null || layer!.band != Band.none) return null;
    Offset at(Offset corner) =>
        _origin + (block.rect.center + rotated(corner - block.rect.center, layer!.angle)) * _scale;
    final box = block.rect.inflate(10 / _scale);
    return (at(box.topLeft), at(box.bottomRight), layer!.isText ? at(box.topRight) : null);
  }

  Layer? _layerAt(Offset point) => _plan!.blocks.reversed.where((b) => b.contains(point)).firstOrNull?.layer;
  int? _cellAt(Offset point) {
    final i = _plan!.cells.indexWhere((c) => c.contains(point));
    return i < 0 ? null : i;
  }

  Future<void> _onTap(TapUpDetails details) async {
    final local = details.localPosition, point = _toPage(local);
    if (_picking case final use?) {
      setState(() => _picking = null);
      final color = await _colorAt(point);
      if (color != null && mounted) {
        use(color);
        commit();
      }
      return;
    }
    if (_handles case (final delete, _, _) when (delete - local).distance < 24) return removeLayer();
    if (_layerAt(point) case final hit?) {
      if (_typing && hit != layer) doneWriting();
      return hit.isText && (hit == layer || hit.text.trim().isEmpty) ? write(hit) : select(layer: hit);
    }
    if (_typing) return doneWriting();
    final hit = _cellAt(point);
    if (hit != null && meme.shot(hit) == null) {
      select();
      return fill(hit);
    }
    select(cell: hit == cell ? null : hit);
  }

  Future<int?> _colorAt(Offset point) async {
    final image = await renderMeme(meme, width: 400);
    final x = (point.dx * .4).round(), y = (point.dy * .4).round();
    final data = await image.toByteData();
    final offset = (y * image.width + x) * 4;
    final inside = x >= 0 && y >= 0 && x < image.width && y < image.height;
    image.dispose();
    if (!inside || data == null) return null;
    return 0xFF000000 | data.getUint8(offset) << 16 | data.getUint8(offset + 1) << 8 | data.getUint8(offset + 2);
  }

  void _onStart(ScaleStartDetails details) {
    if (_typing) return;
    final local = details.localFocalPoint, point = _toPage(local);
    _grip = _Grip.none;
    if (details.pointerCount == 1) {
      if (_handles case (_, final scale, final width)) {
        if ((scale - local).distance < 28) {
          _grip = _Grip.scale;
        } else if (width != null && (width - local).distance < 28) {
          _grip = _Grip.width;
        }
      }
      if (_grip == _Grip.none) {
        // A drag that starts on the selection moves it, even when something else lies on top.
        final held = _plan!.of(layer)?.contains(point) ?? false;
        if ((held ? layer : _layerAt(point)) case final hit?) {
          if (hit != layer) select(layer: hit);
          _grip = _Grip.move;
        }
      }
    } else if (layer != null) {
      _grip = _Grip.move;
    }
    if (_grip == _Grip.none) {
      final hit = _cellAt(point);
      if (hit == null || meme.shot(hit) == null) return;
      if (hit != cell) select(cell: hit);
      _grip = _Grip.cell;
    }
    _from = point;
    _shotFrom = shot == null ? null : Shot.fromJson(shot!.toJson());
    if (layer case final held?) {
      _layerFrom = held.copy();
      _center = _plan!.of(held)?.rect.center ?? point;
    }
  }

  void _onUpdate(ScaleUpdateDetails details) {
    if (_typing || _grip == _Grip.none) return;
    final point = _toPage(details.localFocalPoint);
    setState(() {
      switch (_grip) {
        case _Grip.cell:
          _moveShot(point - _from, details.scale);
        case _Grip.width:
          final reach = rotated(point - _center, -_layerFrom!.angle).dx.abs();
          layer!.width = (reach * 2).clamp(80, pageWidth * 1.4);
        case _Grip.scale:
          final was = _from - _center, now = point - _center;
          if (was.distance > 1) _transform(now.distance / was.distance, now.direction - was.direction);
        case _Grip.move:
          if (layer!.band != Band.none) return;
          if (details.pointerCount > 1) _transform(details.scale, details.rotation);
          _moveLayer(point - _from);
        case _Grip.none:
      }
    });
  }

  void _moveShot(Offset by, double zoom) {
    final to = shot!, from = _shotFrom!, box = _plan!.cells[cell!];
    to.zoom = (from.zoom * zoom).clamp(1, 8);
    final cover = to.cover(box);
    // Dragging by the hidden width goes from one edge (1) to the other (-1). In step with the finger, mirrored or not.
    final spareX = (cover.width - box.width) / 2, spareY = (cover.height - box.height) / 2;
    if (spareX > .5) to.dx = (from.dx - by.dx / spareX).clamp(-1, 1);
    if (spareY > .5) to.dy = (from.dy - by.dy / spareY).clamp(-1, 1);
  }

  void _moveLayer(Offset by) {
    final to = layer!, from = _layerFrom!, area = _plan!.area;
    var x = from.x * pageWidth + by.dx, y = _center.dy + by.dy;
    final snapX = (x - pageWidth / 2).abs() < 12, snapY = (y - area.center.dy).abs() < 12;
    if (snapX) x = pageWidth / 2;
    if (snapY) y = area.center.dy;
    if (snapX && !_guideX || snapY && !_guideY) HapticFeedback.selectionClick();
    _guideX = snapX;
    _guideY = snapY;
    to.x = (x / pageWidth).clamp(0, 1);
    final height = _plan!.of(to)?.size.height ?? 0;
    to.y = ((y + to.anchor * height / 2 - area.top) / area.height).clamp(0, 1);
  }

  void _transform(double factor, double turn) {
    final to = layer!, from = _layerFrom!;
    if (to.band != Band.none) return;
    // Grows from its middle from now on.
    if (to.anchor != 0) {
      to.anchor = 0;
      to.y = (_center.dy - _plan!.area.top) / _plan!.area.height;
    }
    final fit = factor.clamp(60 / from.width, pageWidth * 2 / from.width);
    to.width = from.width * fit;
    if (to.isText) to.size = (from.size * fit).clamp(14, 500);
    var angle = from.angle + turn;
    final right = (angle / (math.pi / 2)).round() * (math.pi / 2);
    final snap = (angle - right).abs() < .06;
    if (snap) angle = right;
    if (snap && !_guideTurn) HapticFeedback.selectionClick();
    _guideTurn = snap;
    to.angle = angle;
  }

  void _onEnd(ScaleEndDetails _) {
    setState(() => _guideX = _guideY = false);
    if (_grip != _Grip.none) commit();
    _grip = _Grip.none;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_typing && layer == null && cell == null,
      onPopInvokedWithResult: _leave,
      child: Scaffold(
        backgroundColor: cs.surfaceContainer,
        appBar: AppBar(
          backgroundColor: cs.surfaceContainer,
          leading: IconButton(
            tooltip: tr('Back', 'Retour'),
            onPressed: () {
              doneWriting();
              Navigator.pop(context);
            },
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          actions: [
            IconButton(
              tooltip: tr('Undo', 'Annuler'),
              onPressed: _now > 0 && !_typing ? () => _travel(-1) : null,
              icon: const Icon(Icons.undo_rounded),
            ),
            IconButton(
              tooltip: tr('Redo', 'Rétablir'),
              onPressed: _now < _history.length - 1 && !_typing ? () => _travel(1) : null,
              icon: const Icon(Icons.redo_rounded),
            ),
            IconButton(
              tooltip: tr('Share', 'Partager'),
              onPressed: _busy ? null : () => _export(() => shareMeme(context, meme)),
              icon: const Icon(Icons.share_rounded),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 12),
              child: FilledButton(
                style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                onPressed: _busy ? null : _toGallery,
                child: Text(tr('Save', 'Enregistrer')),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            Expanded(child: _canvas(cs)),
            if (_typing) _writer(cs) else Tray(this),
          ],
        ),
      ),
    );
  }

  Widget _canvas(ColorScheme cs) => LayoutBuilder(
    builder: (context, box) {
      final plan = Plan(meme, editing: true);
      _plan?.dispose();
      _plan = plan;
      _scale = math.max(.01, math.min((box.maxWidth - 40) / pageWidth, (box.maxHeight - 36) / plan.height));
      _origin = Offset((box.maxWidth - pageWidth * _scale) / 2, (box.maxHeight - plan.height * _scale) / 2);
      return Semantics(
        label: tr('Your meme', 'Ton mème'),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: _onTap,
          onScaleStart: _onStart,
          onScaleUpdate: _onUpdate,
          onScaleEnd: _onEnd,
          child: Stack(
            children: [
              for (final cell in _playing) _video(cell),
              CustomPaint(size: box.biggest, painter: _EditorPainter(this, plan, cs)),
            ],
          ),
        ),
      );
    },
  );

  /// The cells whose video is ready, seen through a hole in the page.
  Iterable<int> get _playing => _players.live.keys.where(
    (cell) => cell < _plan!.cells.length && meme.shot(cell)?.path == _players.live[cell]!.path,
  );

  Widget _video(int cell) {
    Rect onScreen(Rect r) => Rect.fromPoints(_origin + r.topLeft * _scale, _origin + r.bottomRight * _scale);
    final shot = meme.shot(cell)!, playing = _players.live[cell]!, box = _plan!.cells[cell];
    // A little beyond its cell: the page above has the exact edge.
    final seen = onScreen(box).inflate(1);
    Widget picture = RotatedBox(
      quarterTurns: playing.turns,
      child: Texture(textureId: playing.texture),
    );
    if (colorFilter(shot.filter) case final filter?) picture = ColorFiltered(colorFilter: filter, child: picture);
    if (shot.flip) picture = Transform.flip(flipX: true, child: picture);
    return Positioned.fromRect(
      key: ValueKey(playing.texture),
      rect: seen,
      child: ClipRect(
        child: Stack(
          clipBehavior: Clip.none,
          children: [Positioned.fromRect(rect: onScreen(shownAt(shot, box)).shift(-seen.topLeft), child: picture)],
        ),
      ),
    );
  }

  /// The text field that replaces the tray while writing: the page above shows the result live.
  Widget _writer(ColorScheme cs) => Material(
    color: cs.surfaceContainerLow,
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _text,
                focusNode: _focus,
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (text) => setState(() => layer?.text = text),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  hintText: (layer?.hint ?? '').isEmpty ? tr('Your text', 'Ton texte') : layer!.hint,
                ),
              ),
            ),
            IconButton.filled(
              tooltip: tr('Done', 'Terminé'),
              onPressed: doneWriting,
              icon: const Icon(Icons.check_rounded),
            ),
          ],
        ),
      ),
    ),
  );
}

class _EditorPainter extends CustomPainter {
  _EditorPainter(this.editor, this.plan, this.cs);
  final EditorState editor;
  final Plan plan;
  final ColorScheme cs;

  @override
  void paint(Canvas canvas, Size size) {
    final origin = editor._origin, scale = editor._scale;
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    canvas.scale(scale);
    paintMeme(canvas, plan, editor._pictures, holes: editor._playing);

    // Empty cells ask for a picture.
    for (final (i, cell) in plan.cells.indexed) {
      if (editor.meme.shot(i) != null) continue;
      final r = math.min(cell.shortestSide * .16, 70.0);
      canvas.drawCircle(cell.center, r, Paint()..color = ultramarine);
      final plus = Paint()
        ..color = Colors.white
        ..strokeWidth = r * .16
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(cell.center - Offset(r * .42, 0), cell.center + Offset(r * .42, 0), plus);
      canvas.drawLine(cell.center - Offset(0, r * .42), cell.center + Offset(0, r * .42), plus);
    }

    final guide = Paint()
      ..color = lead
      ..strokeWidth = 2 / scale;
    if (editor._guideX) canvas.drawLine(const Offset(pageWidth / 2, 0), Offset(pageWidth / 2, plan.height), guide);
    if (editor._guideY) {
      canvas.drawLine(Offset(0, plan.area.center.dy), Offset(pageWidth, plan.area.center.dy), guide);
    }
    if (editor.cell case final cell? when cell < plan.cells.length) _outline(canvas, plan.cells[cell], scale);
    if (plan.of(editor.layer) case final block?) {
      canvas.save();
      canvas.translate(block.rect.center.dx, block.rect.center.dy);
      canvas.rotate(block.layer.angle);
      canvas.translate(-block.rect.center.dx, -block.rect.center.dy);
      _outline(canvas, block.rect.inflate(10 / scale), scale);
      canvas.restore();
    }
    canvas.restore();

    if (editor._typing) return;
    if (editor._handles case (final delete, final turn, final width)) {
      _handle(canvas, delete, Icons.close_rounded);
      _handle(canvas, turn, Icons.sync_rounded);
      if (width != null) _handle(canvas, width, Icons.swap_horiz_rounded);
    }
  }

  /// White under blue, to be seen on any picture.
  void _outline(Canvas canvas, Rect rect, double scale) {
    final line = Paint()..style = PaintingStyle.stroke;
    canvas.drawRect(
      rect,
      line
        ..color = Colors.white
        ..strokeWidth = 4 / scale,
    );
    canvas.drawRect(
      rect,
      line
        ..color = ultramarine
        ..strokeWidth = 2 / scale,
    );
  }

  void _handle(Canvas canvas, Offset at, IconData icon) {
    canvas.drawCircle(at, 14, Paint()..color = Colors.white);
    canvas.drawCircle(at, 12.5, Paint()..color = ultramarine);
    final glyph = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(fontFamily: icon.fontFamily, fontSize: 16, color: Colors.white),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    glyph.paint(canvas, at - glyph.size.center(Offset.zero));
    glyph.dispose();
  }

  @override
  bool shouldRepaint(_EditorPainter old) => true;
}
