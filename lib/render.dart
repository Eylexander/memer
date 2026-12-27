import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'meme.dart';

/// Decodes a picture of the app's assets (`assets/…`) or files. [width] decodes it smaller.
Future<ui.Image> decode(String path, {int? width}) async {
  final buffer = path.startsWith('assets/')
      ? await ui.ImmutableBuffer.fromAsset(path)
      : await ui.ImmutableBuffer.fromFilePath(path);
  final codec = await ui.instantiateImageCodecFromBuffer(buffer, targetWidth: width, allowUpscaling: false);
  final frame = await codec.getNextFrame();
  codec.dispose();
  return frame.image;
}

typedef Pictures = Map<String, ui.Image>;

/// Decodes the pictures of [meme], except [known] ones. One that can't be read is left out: its cell shows as empty.
Future<Pictures> loadPictures(Meme meme, {Pictures known = const {}, int? width}) async {
  final Pictures pictures = {};
  await Future.wait([
    for (final path in meme.paths.toSet())
      if (!known.containsKey(path))
        decode(path, width: width).then((image) => pictures[path] = image).then<void>((_) {}, onError: (_) {}),
  ]);
  return pictures;
}

/// 4×5 color matrices, applied by the GPU.
final Map<String, (String en, String fr, List<double>?)> filters = {
  'none': ('Original', 'Original', null),
  'mono': ('Black & white', 'Noir et blanc', _saturate(0)),
  'vivid': ('Vivid', 'Vif', _then(_saturate(1.5), _contrast(1.12))),
  'sepia': (
    'Old photo',
    'Vieille photo',
    [.39, .77, .19, 0, 0, .35, .69, .17, 0, 0, .27, .53, .13, 0, 0, 0, 0, 0, 1, 0],
  ),
  'cold': ('Cold', 'Froid', [.88, 0, 0, 0, 0, 0, 1, 0, 0, 4, 0, 0, 1.18, 0, 10, 0, 0, 0, 1, 0]),
  'warm': ('Warm', 'Chaud', [1.15, 0, 0, 0, 10, 0, 1.02, 0, 0, 4, 0, 0, .8, 0, 0, 0, 0, 0, 1, 0]),
  'fried': (
    'Deep fried',
    'Trop cuit',
    _then(_saturate(2.6), _then(_contrast(1.9), [1.25, 0, 0, 0, 20, 0, 1, 0, 0, 0, 0, 0, .7, 0, 0, 0, 0, 0, 1, 0])),
  ),
  'negative': ('Negative', 'Négatif', [-1, 0, 0, 0, 255, 0, -1, 0, 0, 255, 0, 0, -1, 0, 255, 0, 0, 0, 1, 0]),
};

List<double> _saturate(double s) {
  final r = .213 * (1 - s), g = .715 * (1 - s), b = .072 * (1 - s);
  return [r + s, g, b, 0, 0, r, g + s, b, 0, 0, r, g, b + s, 0, 0, 0, 0, 0, 1, 0];
}

List<double> _contrast(double c) {
  final o = 128 * (1 - c);
  return [c, 0, 0, 0, o, 0, c, 0, 0, o, 0, 0, c, 0, o, 0, 0, 0, 1, 0];
}

/// [first], then [second].
List<double> _then(List<double> first, List<double> second) => [
  for (var row = 0; row < 4; row++)
    for (var col = 0; col < 5; col++)
      [for (var k = 0; k < 4; k++) second[row * 5 + k] * first[k * 5 + col]].reduce((a, b) => a + b) +
          (col == 4 ? second[row * 5 + 4] : 0),
];

ColorFilter? colorFilter(String id) => switch (filters[id]?.$3) {
  final matrix? => ColorFilter.matrix(matrix),
  null => null,
};

/// Draws the page in its own units: the caller scales the canvas. The same code paints the screen and the exported file.
void paintMeme(Canvas canvas, Plan plan, Pictures pictures) {
  final meme = plan.meme, page = Offset.zero & plan.size;
  canvas.save();
  canvas.clipRect(page);
  canvas.drawRect(page, Paint()..color = Color(meme.background));

  for (final (i, cell) in plan.cells.indexed) {
    final shot = meme.shot(i);
    final image = pictures[shot?.path];
    if (shot == null || image == null) {
      if (plan.editing) canvas.drawRect(cell, Paint()..color = const Color(0xFFC9CDD6));
      continue;
    }
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(cell, Radius.circular(meme.round)));
    _picture(canvas, image, shot.cover(cell), filter: shot.filter, flip: shot.flip, around: cell.center.dx);
    canvas.restore();
  }
  if (meme.style.frame) {
    final frame = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..color = Color(meme.background).computeLuminance() > .5 ? Colors.black : Colors.white;
    for (final cell in plan.cells) {
      canvas.drawRRect(RRect.fromRectAndRadius(cell.inflate(12), Radius.circular(meme.round)), frame);
    }
  }

  for (final block in plan.blocks) {
    final layer = block.layer, rect = block.rect;
    canvas.save();
    canvas.translate(rect.center.dx, rect.center.dy);
    canvas.rotate(layer.angle);
    canvas.translate(-rect.center.dx, -rect.center.dy);
    // A hint is a ghost of the text to come.
    final opacity = layer.isText && layer.text.trim().isEmpty ? .5 : layer.opacity;
    if (opacity < 1) {
      canvas.saveLayer(null, Paint()..color = Colors.black.withValues(alpha: opacity));
    }
    if (block.fill case final fill?) {
      if (layer.box case final box? when layer.text.trim().isNotEmpty) {
        // As wide as the longest line, not as the whole text box.
        final lines = fill.computeLineMetrics();
        final left = lines.map((l) => l.left).reduce(math.min),
            right = lines.map((l) => l.left + l.width).reduce(math.max);
        final pad = layer.size * .22;
        final label = Rect.fromLTRB(
          rect.left + left - pad,
          rect.top - pad / 2,
          rect.left + right + pad,
          rect.bottom + pad / 2,
        );
        canvas.drawRRect(RRect.fromRectAndRadius(label, Radius.circular(pad * .7)), Paint()..color = Color(box));
      }
      block.outline?.paint(canvas, rect.topLeft);
      fill.paint(canvas, rect.topLeft);
    } else if (pictures[layer.path] case final image?) {
      canvas.clipRRect(RRect.fromRectAndRadius(rect, Radius.circular(layer.round * rect.shortestSide / 2)));
      _picture(canvas, image, rect, filter: layer.filter, flip: layer.flip, around: rect.center.dx);
    }
    if (opacity < 1) canvas.restore();
    canvas.restore();
  }
  canvas.restore();
}

void _picture(
  Canvas canvas,
  ui.Image image,
  Rect to, {
  required String filter,
  required bool flip,
  required double around,
}) {
  if (flip) {
    canvas.translate(around * 2, 0);
    canvas.scale(-1, 1);
  }
  canvas.drawImageRect(
    image,
    Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
    to,
    Paint()
      ..filterQuality = FilterQuality.medium
      ..colorFilter = colorFilter(filter),
  );
}

/// The width at which the sharpest picture keeps all its pixels, within what phones and messengers handle.
int exportWidth(Plan plan, Pictures pictures) {
  var width = 1080.0;
  for (final (i, cell) in plan.cells.indexed) {
    final shot = plan.meme.shot(i);
    if (pictures[shot?.path] case final image?) {
      width = math.max(width, image.width / shot!.cover(cell).width * pageWidth);
    }
  }
  return math.min(math.min(width, 2560), 4096 / plan.height * pageWidth).round();
}

/// The finished meme as an image, [width] pixels wide, or at its best size.
Future<ui.Image> renderMeme(Meme meme, {int? width}) async {
  final pictures = await loadPictures(meme, width: width);
  final plan = Plan(meme);
  final pixels = width ?? exportWidth(plan, pictures);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(pixels / pageWidth);
  paintMeme(canvas, plan, pictures);
  final drawing = recorder.endRecording();
  final image = await drawing.toImage(pixels, (pixels * plan.height / pageWidth).round());
  drawing.dispose();
  plan.dispose();
  for (final picture in pictures.values) {
    picture.dispose();
  }
  return image;
}
