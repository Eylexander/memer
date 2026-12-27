import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/painting.dart';

/// French on a French phone, English everywhere else.
bool get french => PlatformDispatcher.instance.locale.languageCode == 'fr';
String tr(String en, String fr) => french ? fr : en;

/// Every meme is laid out on a page this wide, whatever the screen or the exported size.
const pageWidth = 1000.0;
const _bandPad = 38.0;

enum Band { none, top, bottom }

/// Text or a sticker (when [path] is set) placed on the page.
class Layer {
  Layer({
    this.text = '',
    this.hint = '',
    this.role = -1,
    this.path,
    this.aspect = 1,
    this.x = .5,
    this.y = .5,
    this.anchor = 0,
    this.width = 900,
    this.size = 100,
    this.angle = 0,
    this.font = 'Anton',
    this.color = 0xFFFFFFFF,
    this.outline = 0xFF000000,
    this.stroke = .14,
    this.box,
    this.align = TextAlign.center,
    this.caps = false,
    this.band = Band.none,
    this.opacity = 1,
    this.round = 0,
    this.filter = 'none',
    this.flip = false,
  });

  String text, hint, font, filter;

  /// Its rank among the texts that came with the style, or -1 when the user added it.
  int role;
  String? path;

  /// [x] is a fraction of the page's width, [y] of the picture area's height. [y] is the top edge when [anchor] is -1,
  /// the middle at 0, the bottom edge at 1: a top caption grows downward, a bottom one upward.
  double aspect, x, y, anchor, width, size, angle, stroke, opacity, round;
  int color, outline;
  int? box;
  TextAlign align;
  bool caps, flip;

  /// In a band above or below the picture instead of on it. The band is as tall as its text.
  Band band;

  bool get isText => path == null;
  String get shown => caps ? text.toUpperCase() : text;

  Map<String, Object?> toJson() => {
    'text': text, 'hint': hint, 'role': role, 'path': path, 'aspect': aspect, 'x': x, 'y': y, 'anchor': anchor, //
    'width': width, 'size': size, 'angle': angle, 'font': font, 'color': color, 'outline': outline, 'stroke': stroke,
    'box': box, 'align': align.name, 'caps': caps, 'band': band.name, 'opacity': opacity, 'round': round,
    'filter': filter, 'flip': flip,
  };

  factory Layer.fromJson(Map<String, dynamic> j) {
    double d(String key) => (j[key] as num).toDouble();
    return Layer(
      text: j['text'],
      hint: j['hint'],
      role: j['role'],
      path: j['path'],
      aspect: d('aspect'),
      x: d('x'),
      y: d('y'), //
      anchor: d('anchor'),
      width: d('width'),
      size: d('size'),
      angle: d('angle'),
      font: j['font'],
      color: j['color'],
      outline: j['outline'],
      stroke: d('stroke'),
      box: j['box'],
      align: TextAlign.values.byName(j['align']),
      caps: j['caps'],
      band: Band.values.byName(j['band']),
      opacity: d('opacity'),
      round: d('round'),
      filter: j['filter'],
      flip: j['flip'],
    );
  }

  Layer copy() => Layer.fromJson(toJson());
}

/// A picture in one of the style's cells. It always covers the cell; [dx] and [dy] (-1 to 1) choose the visible part.
class Shot {
  Shot(
    this.path,
    this.aspect, {
    this.zoom = 1,
    this.dx = 0,
    this.dy = 0,
    this.flip = false,
    this.filter = 'none',
    this.length = 0,
    this.from = 0,
    int? to,
    this.sound,
  }) : to = to ?? length;

  String path, filter;
  double aspect, zoom, dx, dy;
  bool flip;

  /// In ms. 0 for a still picture. A video plays between [from] and [to], again and again.
  int length, from, to;

  /// Whether the video is heard, or null when it has no sound.
  bool? sound;

  bool get moving => length > 0;

  /// The whole picture's rectangle once it covers [cell].
  Rect cover(Rect cell) {
    final width = math.max(cell.width, cell.height * aspect) * zoom;
    final height = width / aspect;
    return Rect.fromLTWH(
      cell.left - (width - cell.width) * (1 + dx) / 2,
      cell.top - (height - cell.height) * (1 + dy) / 2,
      width,
      height,
    );
  }

  Map<String, Object?> toJson() => {
    'path': path, 'aspect': aspect, 'zoom': zoom, 'dx': dx, 'dy': dy, 'flip': flip, 'filter': filter, //
    if (moving) ...{'length': length, 'from': from, 'to': to, 'sound': sound},
  };

  factory Shot.fromJson(Map<String, dynamic> j) {
    double d(String key) => (j[key] as num).toDouble();
    return Shot(
      j['path'],
      d('aspect'),
      zoom: d('zoom'),
      dx: d('dx'),
      dy: d('dy'),
      flip: j['flip'],
      filter: j['filter'],
      length: j['length'] ?? 0,
      from: j['from'] ?? 0,
      to: j['to'],
      sound: j['sound'],
    );
  }
}

/// A starting point: where the pictures and the texts go.
class Style {
  const Style(
    this.id,
    this.en,
    this.fr,
    this.cells, {
    this.auto = false,
    this.ratio = 1,
    this.background = 0xFFFFFFFF,
    this.margin = 0,
    this.gap = 0,
    this.frame = false,
    this.texts = _noTexts,
  });

  final String id, en, fr;

  /// Fractions of the picture area.
  final List<Rect> cells;

  /// The page follows the shape of its only picture, until a format is chosen.
  final bool auto;
  final double ratio, margin, gap;
  final int background;
  final bool frame;
  final List<Layer> Function() texts;

  String get name => tr(en, fr);
  bool get collage => id.startsWith('grid');

  static Style byId(String id) => styles.firstWhere((s) => s.id == id, orElse: () => styles.first);
}

List<Layer> _noTexts() => [];

const _full = [Rect.fromLTWH(0, 0, 1, 1)];
Rect _cell(double x, double y, double w, double h) => Rect.fromLTWH(x, y, w, h);

List<Rect> _rows(List<int> counts) => [
  for (final (r, n) in counts.indexed)
    for (var c = 0; c < n; c++) _cell(c / n, r / counts.length, 1 / n, 1 / counts.length),
];

Style _grid(String id, List<Rect> cells, {double ratio = 1}) =>
    Style('grid-$id', 'Collage', 'Collage', cells, ratio: ratio, margin: 16, gap: 16);

Layer _onWhite(String hint, int role, double x, double y, double width, {double size = 62}) => Layer(
  hint: hint,
  role: role,
  x: x,
  y: y,
  width: width,
  size: size,
  font: 'Archivo',
  color: 0xFF000000,
  stroke: 0, //
);

final List<Style> styles = [
  Style(
    'classic',
    'Classic',
    'Classique',
    _full, //
    auto: true,
    texts: () => [
      Layer(hint: tr('Top text', 'Texte du haut'), role: 0, y: .03, anchor: -1, caps: true),
      Layer(hint: tr('Bottom text', 'Texte du bas'), role: 1, y: .97, anchor: 1, caps: true),
    ],
  ),
  Style(
    'caption',
    'Caption above',
    'Légende',
    _full, //
    auto: true,
    texts: () => [
      _onWhite(tr('When you…', 'Quand tu…'), 0, .5, 0, 916)
        ..band = Band.top
        ..align = TextAlign.left,
    ],
  ),
  Style(
    'choice',
    'This, not that',
    'Plutôt ça',
    [_cell(0, 0, .5, .5), _cell(0, .5, .5, .5)], //
    gap: 8,
    texts: () => [
      _onWhite(tr('Not this', 'Pas ça'), 0, .75, .25, 440),
      _onWhite(tr('This', 'Plutôt ça'), 1, .75, .75, 440),
    ],
  ),
  Style(
    'versus',
    'Versus',
    'Versus',
    [_cell(0, 0, .5, 1), _cell(.5, 0, .5, 1)], //
    ratio: 1.25,
    gap: 8,
    texts: () => [
      Layer(hint: tr('Them', 'Eux'), role: 0, x: .25, y: .96, anchor: 1, width: 460, size: 72, caps: true),
      Layer(hint: tr('Me', 'Moi'), role: 1, x: .75, y: .96, anchor: 1, width: 460, size: 72, caps: true),
    ],
  ),
  Style(
    'poster',
    'Poster',
    'Affiche',
    _full, //
    auto: true,
    background: 0xFF000000,
    margin: 80,
    frame: true,
    texts: () => [
      Layer(hint: tr('Title', 'Titre'), role: 0, band: Band.bottom, font: 'Old Standard', size: 104, stroke: 0)
        ..caps = true,
      Layer(
        hint: tr('The punchline', 'La chute'),
        role: 1,
        band: Band.bottom,
        font: 'Old Standard',
        size: 46,
        stroke: 0,
      ),
    ],
  ),
  Style(
    'steps',
    'Step by step',
    'Étapes',
    [for (var i = 0; i < 4; i++) _cell(.45, i / 4, .55, .25)], //
    ratio: .75,
    gap: 8,
    texts: () => [
      for (var i = 0; i < 4; i++) _onWhite(tr('Step ${i + 1}', 'Étape ${i + 1}'), i, .225, .125 + i / 4, 400),
    ],
  ),
  const Style('free', 'Blank page', 'Page blanche', [], background: 0xFFF2C53D),
  _grid('2h', _rows([2])),
  _grid('2v', _rows([1, 1])),
  _grid('3h', _rows([3]), ratio: 1.5),
  _grid('3v', _rows([1, 1, 1]), ratio: .75),
  _grid('1-2', _rows([1, 2])),
  _grid('2-1', _rows([2, 1])),
  _grid('left', [_cell(0, 0, .5, 1), _cell(.5, 0, .5, .5), _cell(.5, .5, .5, .5)]),
  _grid('2-2', _rows([2, 2])),
  _grid('1-3', [_cell(0, 0, 1, .64), for (var i = 0; i < 3; i++) _cell(i / 3, .64, 1 / 3, .36)]),
  _grid('2-3', _rows([2, 3])),
  _grid('3-3', _rows([3, 3]), ratio: 1.5),
  _grid('2-2-2', _rows([2, 2, 2]), ratio: .75),
  _grid('3-3-3', _rows([3, 3, 3])),
];

class Meme {
  Meme(
    this.id,
    this.styleId,
    this.layers,
    this.shots, {
    this.ratio,
    required this.background,
    this.margin = 0,
    this.gap = 0,
    this.round = 0,
  });

  factory Meme.of(Style style, {List<Shot?> shots = const []}) => Meme(
    DateTime.now().microsecondsSinceEpoch.toRadixString(36), //
    style.id,
    style.texts(),
    [...shots],
    background: style.background,
    margin: style.margin,
    gap: style.gap,
  );

  final String id;
  String styleId;
  List<Layer> layers;

  /// One per cell. May be shorter (cells still empty) or longer: a style with fewer cells keeps the others aside.
  List<Shot?> shots;

  /// Width / height of the page, or null for the style's own shape.
  double? ratio;
  int background;
  double margin, gap, round;

  Style get style => Style.byId(styleId);
  Shot? shot(int cell) => cell < shots.length ? shots[cell] : null;

  /// The cells where a video or a GIF plays.
  List<int> get moving => [
    for (var i = 0; i < style.cells.length; i++)
      if (shot(i)?.moving ?? false) i,
  ];

  /// The longest video decides, in ms.
  int get length => moving.map((i) => shot(i)!.to - shot(i)!.from).fold(0, math.max);

  /// The cell that is heard: one at most, several would be a din.
  int? get heard => moving.where((i) => shot(i)!.sound ?? false).firstOrNull;

  /// Turns on the sound of [cell], or none, and the others' off.
  void hear(int? cell) {
    for (final (i, shot) in shots.indexed) {
      if (shot?.sound != null) shot!.sound = i == cell;
    }
  }

  void put(int cell, Shot? shot) {
    while (shots.length <= cell) {
      shots.add(null);
    }
    shots[cell] = shot;
  }

  Iterable<String> get paths => [...shots.nonNulls.map((s) => s.path), ...layers.map((l) => l.path).nonNulls];

  /// Moves the pictures and the words already typed into another style.
  void restyle(Style next) {
    final written = [
      for (final l in layers)
        if (l.role >= 0 && l.text.trim().isNotEmpty) l,
    ];
    final added = [
      for (final l in layers)
        if (l.role < 0) l,
    ];
    final texts = next.texts();
    for (final (i, layer) in texts.indexed) {
      final last = i == texts.length - 1;
      layer.text = (last ? written.skip(i) : written.skip(i).take(1)).map((l) => l.text).join('\n');
    }
    if (texts.isEmpty) {
      // No place of their own there: they stay as free texts.
      for (final (i, layer) in written.indexed) {
        texts.add(Layer(text: layer.text, y: (i + 1) / (written.length + 1), size: 80, caps: layer.caps));
      }
    }
    layers = [...texts, ...added];
    shots = [...shots.nonNulls];
    styleId = next.id;
    ratio = null;
    background = next.background;
    margin = next.margin;
    gap = next.gap;
  }

  Map<String, Object?> toJson() => {
    'id': id, 'style': styleId, 'ratio': ratio, 'background': background, 'margin': margin, 'gap': gap, //
    'round': round, 'shots': [for (final s in shots) s?.toJson()], 'layers': [for (final l in layers) l.toJson()],
  };

  factory Meme.fromJson(Map<String, dynamic> j, {String? id}) => Meme(
    id ?? j['id'],
    j['style'],
    [for (final l in j['layers'] as List) Layer.fromJson(l)],
    [for (final s in j['shots'] as List) s == null ? null : Shot.fromJson(s)],
    ratio: (j['ratio'] as num?)?.toDouble(),
    background: j['background'],
    margin: (j['margin'] as num).toDouble(),
    gap: (j['gap'] as num).toDouble(),
    round: (j['round'] as num).toDouble(),
  );
}

/// A layer once laid out: its unrotated rectangle, and its text when it has one.
class Block {
  Block(this.layer, this.size, {this.fill, this.outline});
  final Layer layer;
  final Size size;
  final TextPainter? fill, outline;
  late Rect rect;

  /// [point] seen from the unrotated rectangle.
  Offset unrotate(Offset point) => rect.center + rotated(point - rect.center, -layer.angle);
  bool contains(Offset point) => rect.inflate(14).contains(unrotate(point));
}

Offset rotated(Offset v, double angle) => Offset.fromDirection(v.direction + angle, v.distance);

/// Where everything goes on the page. With [editing], empty texts show their hint; otherwise they take no room.
class Plan {
  Plan(this.meme, {this.editing = false}) {
    final style = meme.style;
    blocks = [for (final layer in meme.layers) ?_block(layer)];
    double band(Band where) => blocks.where((b) => b.layer.band == where).fold(0, (h, b) => h + b.size.height);
    final top = band(Band.top), bottom = band(Band.bottom);
    // Inside a margin (the poster), the bottom band already has its space above.
    final padTop = top > 0 ? _bandPad * 2 : 0.0;
    final padBottom = bottom > 0 ? _bandPad * (meme.margin > _bandPad ? 1.4 : 2) : 0.0;
    final bands = top + padTop + bottom + padBottom;

    final double inner;
    if (meme.ratio == null && style.auto) {
      final aspect = (meme.shot(0)?.aspect ?? 1).clamp(.3, 4.0);
      inner = (pageWidth - 2 * meme.margin) / aspect + 2 * meme.margin;
    } else if (meme.ratio == null) {
      inner = pageWidth / style.ratio;
    } else {
      inner = math.max(pageWidth / meme.ratio! - bands, 260);
    }
    height = inner + bands;
    area = Rect.fromLTWH(0, top + padTop, pageWidth, inner);

    final box = area.deflate(meme.margin);
    cells = [
      for (final c in style.cells)
        Rect.fromLTRB(
          box.left + c.left * box.width + (c.left > .001 ? meme.gap / 2 : 0),
          box.top + c.top * box.height + (c.top > .001 ? meme.gap / 2 : 0),
          box.left + c.right * box.width - (c.right < .999 ? meme.gap / 2 : 0),
          box.top + c.bottom * box.height - (c.bottom < .999 ? meme.gap / 2 : 0),
        ),
    ];

    var yTop = padTop / 2, yBottom = area.bottom + (meme.margin > _bandPad ? 0 : padBottom / 2);
    for (final block in blocks) {
      final layer = block.layer, size = block.size;
      switch (layer.band) {
        case Band.top:
          block.rect = Rect.fromLTWH((pageWidth - size.width) / 2, yTop, size.width, size.height);
          yTop += size.height;
        case Band.bottom:
          block.rect = Rect.fromLTWH((pageWidth - size.width) / 2, yBottom, size.width, size.height);
          yBottom += size.height;
        case Band.none:
          final middle = area.top + layer.y * area.height - layer.anchor * size.height / 2;
          block.rect = Rect.fromCenter(
            center: Offset(layer.x * pageWidth, middle),
            width: size.width,
            height: size.height,
          );
      }
    }
  }

  final Meme meme;
  final bool editing;
  late final List<Block> blocks;
  late final List<Rect> cells;
  late final Rect area;
  late final double height;

  Size get size => Size(pageWidth, height);
  Block? of(Layer? layer) => blocks.where((b) => b.layer == layer).firstOrNull;

  Block? _block(Layer layer) {
    if (!layer.isText) return Block(layer, Size(layer.width, layer.width / layer.aspect));
    final empty = layer.text.trim().isEmpty;
    if (empty && !editing) return null;
    final text = empty ? (layer.caps ? layer.hint.toUpperCase() : layer.hint) : layer.shown;
    TextPainter painter(Paint paint) => TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: layer.font,
          fontWeight: layer.font.startsWith('Archivo') ? FontWeight.w800 : FontWeight.w400,
          fontSize: layer.size,
          height: 1.14,
          foreground: paint,
        ),
      ),
      textAlign: layer.align,
      textDirection: TextDirection.ltr,
    )..layout(minWidth: layer.width, maxWidth: layer.width);
    final fill = painter(Paint()..color = Color(layer.color));
    return Block(
      layer,
      Size(layer.width, fill.height),
      fill: fill,
      outline: layer.stroke == 0
          ? null
          : painter(
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = layer.size * layer.stroke
                ..strokeJoin = StrokeJoin.round
                ..color = Color(layer.outline),
            ),
    );
  }

  void dispose() {
    for (final block in blocks) {
      block.fill?.dispose();
      block.outline?.dispose();
    }
  }
}
