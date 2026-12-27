import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'meme.dart';
import 'online.dart';
import 'photos.dart';
import 'render.dart';
import 'store.dart';

/// The two pigments of Vermeer's pearl earring. Wherever the app sketches a meme (style icons, launcher icon), blue is
/// a picture and yellow is text.
const ultramarine = Color(0xFF2A3FBF);
const lead = Color(0xFFF2C53D);

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final cs = ColorScheme.fromSeed(seedColor: ultramarine, brightness: brightness).copyWith(
    primary: dark ? const Color(0xFFAEB9FF) : ultramarine,
    onPrimary: dark ? const Color(0xFF111C6B) : Colors.white,
    // Neutral greys: a tinted surround would change how the pictures' colors look.
    surface: dark ? const Color(0xFF17181C) : const Color(0xFFF4F5F7),
    onSurface: dark ? const Color(0xFFEDEEF2) : const Color(0xFF15171C),
    onSurfaceVariant: dark ? const Color(0xFFA9ADB8) : const Color(0xFF565B67),
    surfaceContainerLowest: dark ? const Color(0xFF101114) : Colors.white,
    surfaceContainerLow: dark ? const Color(0xFF1E2025) : Colors.white,
    surfaceContainer: dark ? const Color(0xFF24262C) : const Color(0xFFE9EBEF),
    surfaceContainerHigh: dark ? const Color(0xFF2C2F36) : const Color(0xFFE1E4EA),
    surfaceContainerHighest: dark ? const Color(0xFF363A43) : const Color(0xFFD6DAE2),
    outlineVariant: dark ? const Color(0xFF363A43) : const Color(0xFFD6DAE2),
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  return ThemeData(
    colorScheme: cs,
    fontFamily: 'Archivo',
    scaffoldBackgroundColor: cs.surface,
    appBarTheme: AppBarTheme(backgroundColor: cs.surface, surfaceTintColor: Colors.transparent),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: cs.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      height: 68,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(48, 48), shape: shape),
    ),
    snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: shape),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: cs.surface, showDragHandle: true),
  );
}

void say(BuildContext context, String message, {String? action, VoidCallback? onAction}) {
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        // With an action, a snack bar would otherwise stay until dismissed.
        persist: false,
        action: action == null ? null : SnackBarAction(label: action, onPressed: onAction!),
      ),
    );
}

/// Turns failures of the phone's side into words. Returns null when [work] failed.
Future<T?> attempt<T>(BuildContext context, Future<T> Function() work, String failure) async {
  try {
    return await work();
  } catch (_) {
    if (context.mounted) say(context, failure);
    return null;
  }
}

String get unreadable => tr("This picture can't be opened.", "Impossible d'ouvrir cette image.");
String get unreachable =>
    tr('This template needs a connection the first time.', 'Ce modèle a besoin de connexion la première fois.');

/// A meme drawn by the real renderer, once, at [width] pixels.
class MemePreview extends StatefulWidget {
  const MemePreview(this.meme, {super.key, this.width = 540});
  final Meme meme;
  final int width;

  @override
  State<MemePreview> createState() => _MemePreviewState();
}

class _MemePreviewState extends State<MemePreview> {
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    _draw();
  }

  Future<void> _draw() async {
    final image = await renderMeme(widget.meme, width: widget.width);
    if (mounted) {
      setState(() => _image = image);
    } else {
      image.dispose();
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: aspectOf(widget.meme),
    child: _image == null
        ? ColoredBox(color: Theme.of(context).colorScheme.surfaceContainer)
        : RawImage(image: _image, fit: BoxFit.cover),
  );
}

double aspectOf(Meme meme) {
  final plan = Plan(meme);
  final aspect = pageWidth / plan.height;
  plan.dispose();
  return aspect;
}

ImageProvider thumb(String path, int width) => ResizeImage(
  path.startsWith('assets/')
      ? AssetImage(path)
      : Online.has(path)
      ? OnlineImage(path)
      : FileImage(File(still(path))) as ImageProvider,
  width: width,
);

/// A style in miniature: blue pictures, yellow texts.
class StyleSketch extends StatelessWidget {
  const StyleSketch(this.style, {super.key, this.height = 56});
  final Style style;
  final double height;

  @override
  Widget build(BuildContext context) {
    final meme = Meme.of(style);
    final aspect = style.auto ? .9 : style.ratio;
    return CustomPaint(
      size: Size(height * aspect, height),
      painter: _SketchPainter(meme, Theme.of(context).colorScheme.surfaceContainerHighest),
    );
  }
}

class _SketchPainter extends CustomPainter {
  _SketchPainter(this.meme, this.paper);
  final Meme meme;
  final Color paper;

  @override
  void paint(Canvas canvas, Size size) {
    final plan = Plan(meme, editing: true);
    final page = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(4));
    canvas.clipRRect(page);
    canvas.drawRRect(
      page,
      Paint()..color = meme.style.collage || meme.background == 0xFFFFFFFF ? paper : Color(meme.background),
    );
    canvas.scale(size.width / pageWidth, size.height / plan.height);
    for (final cell in plan.cells) {
      canvas.drawRect(meme.style.collage ? cell.deflate(8) : cell, Paint()..color = ultramarine);
    }
    for (final block in plan.blocks) {
      final bar = Rect.fromCenter(
        center: block.rect.center,
        width: block.layer.width * (block.layer.size < 50 ? .45 : .72),
        height: block.layer.size < 50 ? 50 : 90,
      );
      canvas.drawRRect(RRect.fromRectAndRadius(bar, const Radius.circular(20)), Paint()..color = lead);
    }
    plan.dispose();
  }

  @override
  bool shouldRepaint(_SketchPainter old) => old.meme.styleId != meme.styleId || old.paper != paper;
}

/// Items of different heights in [columns] columns, each added to the shortest one.
class Masonry extends StatelessWidget {
  const Masonry({super.key, required this.columns, required this.children, required this.weights, this.gap = 12});
  final int columns;
  final List<Widget> children;

  /// Height of each child for a width of 1.
  final List<double> weights;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final heights = List.filled(columns, 0.0), stacks = List.generate(columns, (_) => <Widget>[]);
    for (final (i, child) in children.indexed) {
      var shortest = 0;
      for (var c = 1; c < columns; c++) {
        if (heights[c] < heights[shortest] - .01) shortest = c;
      }
      heights[shortest] += weights[i] + .1;
      stacks[shortest].add(
        Padding(
          padding: EdgeInsets.only(bottom: gap),
          child: child,
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var c = 0; c < columns; c++) ...[
          if (c > 0) SizedBox(width: gap),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: stacks[c]),
          ),
        ],
      ],
    );
  }
}

const templateTiles = SliverGridDelegateWithMaxCrossAxisExtent(
  maxCrossAxisExtent: 200,
  mainAxisSpacing: 14,
  crossAxisSpacing: 12,
  childAspectRatio: .86,
);

/// Templates to choose from, with search. [onLong] opens a template's own options.
class TemplateGrid extends StatefulWidget {
  const TemplateGrid({super.key, required this.onPick, this.header, this.controller});
  final void Function(Template) onPick;
  final Widget? header;
  final ScrollController? controller;

  @override
  State<TemplateGrid> createState() => _TemplateGridState();
}

class _TemplateGridState extends State<TemplateGrid> {
  String _query = '';

  /// The words looked for online: only when asked, not at each letter.
  String _online = '';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final found = store.templates.where((t) => t.matches(_query)).toList();
        return CustomScrollView(
          controller: widget.controller,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(child: widget.header),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              sliver: SliverToBoxAdapter(
                child: TextField(
                  onChanged: (text) => setState(() => _query = text.trim()),
                  onSubmitted: (text) => setState(() => _online = text.trim()),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: tr('Search a template', 'Chercher un modèle'),
                    prefixIcon: const Icon(Icons.search_rounded),
                    filled: true,
                    fillColor: cs.surfaceContainer,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
              ),
            ),
            if (store.popular.isEmpty && store.offline)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr(
                            'Popular memes need a connection the first time.',
                            'Les mèmes populaires ont besoin de connexion la première fois.',
                          ),
                          style: TextStyle(color: cs.onSurfaceVariant),
                        ),
                      ),
                      TextButton(onPressed: store.refresh, child: Text(tr('Try again', 'Réessayer'))),
                    ],
                  ),
                ),
              ),
            if (found.isEmpty)
              SliverPadding(
                padding: const EdgeInsets.all(32),
                sliver: SliverToBoxAdapter(
                  child: Text(
                    tr('No template called “$_query”.', 'Aucun modèle ne correspond à « $_query ».'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                ),
              ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              sliver: SliverGrid.builder(
                gridDelegate: templateTiles,
                itemCount: found.length,
                itemBuilder: (context, i) => _tile(context, found[i]),
              ),
            ),
            if (_query.isNotEmpty) ...[
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                sliver: SliverToBoxAdapter(
                  child: _online == _query
                      ? Text(
                          tr('Free photos online', 'Photos libres en ligne'),
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
                        )
                      : FilledButton.tonalIcon(
                          onPressed: () => setState(() => _online = _query),
                          icon: const Icon(Icons.travel_explore_rounded),
                          label: Text(tr('Search photos online', 'Chercher des photos en ligne')),
                        ),
                ),
              ),
              if (_online == _query) PhotoResults(_query, key: ValueKey(_query), onPick: widget.onPick),
            ],
          ],
        );
      },
    );
  }

  Widget _tile(BuildContext context, Template template) {
    final cs = Theme.of(context).colorScheme;
    final loved = store.favorites.contains(template.path);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Semantics(
                button: true,
                label: template.name,
                child: Material(
                  clipBehavior: Clip.antiAlias,
                  borderRadius: BorderRadius.circular(4),
                  color: cs.surfaceContainer,
                  child: Ink.image(
                    image: thumb(template.path, 480),
                    fit: BoxFit.cover,
                    alignment: const Alignment(0, -.5),
                    onImageError: (_, _) {},
                    child: InkWell(
                      onTap: () => widget.onPick(template),
                      onLongPress: template.own ? () => _forget(context, template) : null,
                    ),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.bottomRight,
                child: IconButton(
                  tooltip: loved
                      ? tr('Remove from favorites', 'Retirer des favoris')
                      : tr('Add to favorites', 'Ajouter aux favoris'),
                  onPressed: () => store.toggleFavorite(template),
                  icon: Icon(
                    loved ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                    color: loved ? lead : Colors.white,
                    shadows: const [Shadow(blurRadius: 6, color: Colors.black87)],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          template.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
      ],
    );
  }

  Future<void> _forget(BuildContext context, Template template) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Remove “${template.name}”?', 'Retirer « ${template.name} » ?')),
        content: Text(tr('Memes made with it are kept.', 'Les mèmes faits avec cette image sont conservés.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel', 'Annuler'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Remove', 'Retirer'))),
        ],
      ),
    );
    if (sure ?? false) await store.forget(template);
  }
}

/// Asks where pictures come from: gallery, camera or the templates. Returns their paths, or nothing if cancelled.
/// Without [video], a GIF gives its first picture.
Future<List<String>> choosePictures(BuildContext context, {int max = 1, bool video = true}) async {
  final picked = await showModalBottomSheet<List<String>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) {
      Future<void> from(Future<List<String>> Function() source) async {
        final paths = await attempt(context, source, unreadable);
        if (paths != null && paths.isNotEmpty && context.mounted) Navigator.pop(context, paths);
      }

      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: .7,
        maxChildSize: .95,
        builder: (context, controller) => TemplateGrid(
          controller: controller,
          onPick: (template) => Navigator.pop(context, [template.path]),
          header: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SourceButtons(
              video: video,
              onGallery: () => from(() => Phone.pick(max: max, video: video)),
              onCamera: () => from(Phone.camera),
            ),
          ),
        ),
      );
    },
  );
  return picked ?? [];
}

class SourceButtons extends StatelessWidget {
  const SourceButtons({super.key, this.video = true, required this.onGallery, required this.onCamera});
  final bool video;
  final VoidCallback onGallery, onCamera;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: FilledButton.icon(
          onPressed: onGallery,
          icon: const Icon(Icons.photo_library_rounded),
          label: Text(video ? tr('Photo or video', 'Photo ou vidéo') : tr('Choose a photo', 'Choisir une photo')),
        ),
      ),
      const SizedBox(width: 8),
      FilledButton.tonalIcon(
        onPressed: onCamera,
        icon: const Icon(Icons.photo_camera_rounded),
        label: Text(tr('Camera', 'Appareil photo')),
      ),
    ],
  );
}

/// A picture or a video with its shape, ready to go in a cell.
Future<Shot> shotFor(String path) async {
  final (length, sound) = path.endsWith('.mp4') ? await Phone.describe(path) : (0, false);
  final image = await decode(path);
  final shot = Shot(path, image.width / image.height, length: length, sound: sound ? true : null);
  image.dispose();
  return shot;
}

/// Writes [meme], after asking how when it moves. Returns where, or null when cancelled.
Future<String?> exportMeme(BuildContext context, Meme meme, {bool gallery = false}) async {
  if (meme.moving.isEmpty) {
    final image = await renderMeme(meme);
    try {
      return await Phone.export(image, gallery: gallery);
    } finally {
      image.dispose();
    }
  }
  final gif = await _askFormat(context, meme);
  if (gif == null || !context.mounted) return null;
  final navigator = Navigator.of(context);
  final waiting = DialogRoute<void>(context: context, barrierDismissible: false, builder: (_) => const _Writing());
  navigator.push(waiting).ignore();
  try {
    return await Phone.exportVideo(meme, gif: gif, gallery: gallery);
  } finally {
    if (waiting.isActive) navigator.removeRoute(waiting);
  }
}

/// Whether to write a GIF rather than a video, or null when cancelled.
Future<bool?> _askFormat(BuildContext context, Meme meme) => showModalBottomSheet<bool>(
  context: context,
  builder: (context) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const Icon(Icons.movie_rounded),
          title: Text(tr('Video', 'Vidéo')),
          subtitle: Text(
            meme.heard == null
                ? tr('MP4, best quality', 'MP4, la meilleure qualité')
                : tr('MP4, best quality, with sound', 'MP4, la meilleure qualité, avec le son'),
          ),
          onTap: () => Navigator.pop(context, false),
        ),
        ListTile(
          enabled: meme.length <= longestGif,
          leading: const Icon(Icons.gif_box_rounded),
          title: const Text('GIF'),
          subtitle: Text(
            meme.length <= longestGif
                ? tr('Plays by itself everywhere, without sound', 'Se lance tout seul partout, sans le son')
                : tr(
                    '${longestGif ~/ 1000} seconds at most: trim the video first',
                    "${longestGif ~/ 1000} secondes au plus : coupe d'abord la vidéo",
                  ),
          ),
          onTap: () => Navigator.pop(context, true),
        ),
        const SizedBox(height: 12),
      ],
    ),
  ),
);

class _Writing extends StatelessWidget {
  const _Writing();

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    child: AlertDialog(
      title: Text(tr('Writing the meme', 'Écriture du mème')),
      content: ValueListenableBuilder(
        valueListenable: Phone.progress,
        builder: (_, value, _) =>
            LinearProgressIndicator(value: value == 0 ? null : value, semanticsLabel: tr('Progress', 'Progression')),
      ),
      actions: [TextButton(onPressed: Phone.cancel, child: Text(tr('Cancel', 'Annuler')))],
    ),
  );
}

void registerLicenses() => LicenseRegistry.addLicense(() async* {
  yield LicenseEntryWithLineBreaks([
    'Anton, Archivo, Bangers, Comic Neue, Creepster, Old Standard, Pacifico, Press Start 2P, UnifrakturCook',
  ], await rootBundle.loadString('assets/fonts/OFL.txt'));
  yield LicenseEntryWithLineBreaks([
    'Permanent Marker, Special Elite',
  ], await rootBundle.loadString('assets/fonts/APACHE.txt'));
});
