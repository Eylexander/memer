import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'editor.dart';
import 'meme.dart';
import 'render.dart';
import 'ui.dart';

enum Panel { style, format, frame, background, font, color, outline, label, size, filter, look, trim }

/// Fonts by family, with the name shown. All free (assets/fonts).
const _fonts = {
  'Anton': 'Mème',
  'Archivo': 'Archivo',
  'Comic Neue': 'Comic',
  'Bangers': 'Bangers',
  'Permanent Marker': 'Marker',
  'Old Standard': 'Old Standard',
  'Special Elite': 'Typewriter',
  'Press Start 2P': 'Pixel',
  'Pacifico': 'Pacifico',
  'Creepster': 'Creepster',
  'UnifrakturCook': 'Fraktur',
};

const _colors = [
  0xFFFFFFFF, 0xFF000000, 0xFFF2C53D, 0xFFFF7A1A, 0xFFE5322D, 0xFFFF5FA2, 0xFF8E44D6, 0xFF2A3FBF, 0xFF1E9BF0, //
  0xFF17A88B, 0xFF4CC23A, 0xFF8A5A36, 0xFF8C919C,
];

/// The tools for what is selected (a text, a sticker, a picture or nothing), and the open one's settings above them.
class Tray extends StatelessWidget {
  const Tray(this.editor, {super.key});
  final EditorState editor;

  Meme get meme => editor.meme;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final layer = editor.layer, shot = editor.shot;
    return Material(
      color: cs.surfaceContainerLow,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AnimatedSize(
              duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 160),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: editor.panel == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(padding: const EdgeInsets.only(top: 10), child: _panel(context, editor.panel!)),
            ),
            SingleChildScrollView(
              key: ValueKey((layer, editor.cell)),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: switch ((layer, shot)) {
                  (final Layer l, _) => l.isText ? _textTools(l) : _stickerTools(l),
                  (_, final Shot s) => _shotTools(context, s),
                  _ => _pageTools(),
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tool(IconData icon, String label, {VoidCallback? onTap, Panel? panel}) =>
      _Tool(icon, label, open: panel != null && editor.panel == panel, onTap: onTap ?? () => editor.open(panel));

  List<Widget> _pageTools() => [
    _tool(Icons.title_rounded, tr('Text', 'Texte'), onTap: editor.addText),
    _tool(Icons.add_reaction_rounded, tr('Sticker', 'Autocollant'), onTap: editor.addSticker),
    _tool(Icons.dashboard_rounded, tr('Style', 'Style'), panel: Panel.style),
    _tool(Icons.aspect_ratio_rounded, tr('Format', 'Format'), panel: Panel.format),
    _tool(Icons.format_color_fill_rounded, tr('Background', 'Fond'), panel: Panel.background),
    if (meme.style.cells.isNotEmpty) _tool(Icons.crop_din_rounded, tr('Borders', 'Bordures'), panel: Panel.frame),
  ];

  List<Widget> _textTools(Layer l) => [
    _tool(Icons.edit_rounded, tr('Edit', 'Modifier'), onTap: () => editor.write(l)),
    _tool(Icons.font_download_rounded, tr('Font', 'Police'), panel: Panel.font),
    _tool(Icons.palette_rounded, tr('Color', 'Couleur'), panel: Panel.color),
    _tool(Icons.border_color_rounded, tr('Outline', 'Contour'), panel: Panel.outline),
    _tool(Icons.label_rounded, tr('Label', 'Étiquette'), panel: Panel.label),
    _tool(Icons.format_size_rounded, tr('Size', 'Taille'), panel: Panel.size),
    _tool(
      switch (l.align) {
        TextAlign.left => Icons.format_align_left_rounded,
        TextAlign.right => Icons.format_align_right_rounded,
        _ => Icons.format_align_center_rounded,
      },
      tr('Align', 'Aligner'),
      onTap: () => editor.commit(
        () => l.align = switch (l.align) {
          TextAlign.left => TextAlign.center,
          TextAlign.center => TextAlign.right,
          _ => TextAlign.left,
        },
      ),
    ),
    _tool(
      Icons.text_fields_rounded,
      l.caps ? tr('Capitals on', 'Majuscules : oui') : tr('Capitals off', 'Majuscules : non'),
      onTap: () => editor.commit(() => l.caps = !l.caps),
    ),
    ..._layerTools(l),
  ];

  List<Widget> _stickerTools(Layer l) => [
    _tool(Icons.auto_fix_high_rounded, tr('Filter', 'Filtre'), panel: Panel.filter),
    _tool(Icons.rounded_corner_rounded, tr('Look', 'Aspect'), panel: Panel.look),
    _tool(Icons.flip_rounded, tr('Mirror', 'Miroir'), onTap: () => editor.commit(() => l.flip = !l.flip)),
    ..._layerTools(l),
  ];

  List<Widget> _layerTools(Layer l) => [
    if (l.band == Band.none)
      _tool(
        Icons.layers_rounded,
        meme.layers.last == l ? tr('To back', 'Derrière') : tr('To front', 'Devant'),
        onTap: editor.raiseLayer,
      ),
    _tool(Icons.copy_rounded, tr('Duplicate', 'Dupliquer'), onTap: editor.duplicateLayer),
    _tool(Icons.delete_rounded, tr('Delete', 'Supprimer'), onTap: editor.removeLayer),
  ];

  List<Widget> _shotTools(BuildContext context, Shot s) => [
    _tool(Icons.image_rounded, tr('Replace', 'Remplacer'), onTap: () => editor.fill(editor.cell!)),
    if (s.moving) _tool(Icons.content_cut_rounded, tr('Trim', 'Couper'), panel: Panel.trim),
    if (s.sound != null) _soundTool(on: meme.heard == editor.cell),
    _tool(Icons.auto_fix_high_rounded, tr('Filter', 'Filtre'), panel: Panel.filter),
    _tool(Icons.flip_rounded, tr('Mirror', 'Miroir'), onTap: () => editor.commit(() => s.flip = !s.flip)),
    _tool(
      Icons.fit_screen_rounded,
      tr('Recenter', 'Recentrer'),
      onTap: () => editor.commit(() {
        s.zoom = 1;
        s.dx = s.dy = 0;
      }),
    ),
    if (!s.path.startsWith('assets/'))
      _tool(
        Icons.bookmark_add_rounded,
        tr('Keep as template', 'Garder en modèle'),
        onTap: () => keepTemplate(context, s.path),
      ),
    _tool(
      Icons.delete_rounded,
      tr('Remove', 'Retirer'),
      onTap: () {
        final cell = editor.cell!;
        editor.select();
        editor.commit(() => meme.put(cell, null));
      },
    ),
  ];

  Widget _soundTool({required bool on}) => _tool(
    on ? Icons.volume_up_rounded : Icons.volume_off_rounded,
    on ? tr('Sound on', 'Son : oui') : tr('Sound off', 'Son : non'),
    onTap: () => editor.commit(() => meme.hear(on ? null : editor.cell)),
  );

  /// The part of the video to keep. The page shows the picture under the finger.
  Widget _trim(Shot s) {
    String time(int ms) => '${ms ~/ 60000}:${(ms % 60000 / 1000).toStringAsFixed(1).padLeft(4, '0')}';
    final least = math.min(300, s.length);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(time(s.from)),
              Text(
                tr('${time(s.to - s.from)} kept', '${time(s.to - s.from)} gardées'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              Text(time(s.to)),
            ],
          ),
        ),
        RangeSlider(
          values: RangeValues(s.from.toDouble(), s.to.toDouble()),
          max: s.length.toDouble(),
          semanticFormatterCallback: (v) => time(v.round()),
          onChanged: (v) {
            final start = v.start.round() != s.from;
            editor.preview(() {
              if (start) s.from = v.start.round().clamp(0, s.to - least);
              if (!start) s.to = v.end.round().clamp(s.from + least, s.length);
            });
            editor.scrub(start ? s.from : s.to);
          },
          onChangeEnd: (_) {
            editor.commit();
            editor.scrub(null);
          },
        ),
      ],
    );
  }

  Widget _panel(BuildContext context, Panel panel) {
    final layer = editor.layer, shot = editor.shot;
    return switch (panel) {
      Panel.style => _strip(92, [
        for (final style in styles)
          _Choice(
            selected: style.id == meme.styleId,
            label: style.collage ? '${style.cells.length} photos' : style.name,
            onTap: () => editor.commit(() => meme.restyle(style)),
            child: StyleSketch(style, height: 48),
          ),
      ]),
      Panel.format => _strip(48, [
        for (final (label, ratio) in [
          (tr('Automatic', 'Automatique'), null),
          (tr('Square', 'Carré'), 1.0),
          ('4:5', .8),
          ('9:16', 9 / 16),
          ('16:9', 16 / 9),
          ('3:2', 1.5),
        ])
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: ChoiceChip(
              label: Text(label),
              selected: meme.ratio == ratio,
              onSelected: (_) => editor.commit(() => meme.ratio = ratio),
            ),
          ),
      ]),
      Panel.frame => Column(
        children: [
          _slider(tr('Margin', 'Marge'), meme.margin, 0, 120, (v) => meme.margin = v),
          if (meme.style.cells.length > 1) _slider(tr('Gap', 'Écart'), meme.gap, 0, 80, (v) => meme.gap = v),
          _slider(tr('Corners', 'Arrondi'), meme.round, 0, 120, (v) => meme.round = v),
        ],
      ),
      Panel.background => _Colors(editor, meme.background, (c) => meme.background = c!),
      Panel.font => _strip(52, [
        for (final MapEntry(key: family, value: name) in _fonts.entries)
          _Choice(
            selected: layer!.font == family,
            onTap: () => editor.commit(() => layer.font = family),
            child: Text(
              name,
              style: TextStyle(
                fontFamily: family,
                fontSize: family == 'Press Start 2P' ? 14 : 20,
                fontWeight: family == 'Archivo' ? FontWeight.w800 : null,
              ),
            ),
          ),
      ]),
      Panel.color => _Colors(editor, layer!.color, (c) {
        layer.color = c!;
        // The same color inside and around would be a blob.
        if (layer.outline == c) layer.outline = Color(c).computeLuminance() > .5 ? 0xFF000000 : 0xFFFFFFFF;
      }),
      Panel.outline => Column(
        children: [
          _slider(tr('Thickness', 'Épaisseur'), layer!.stroke, 0, .3, (v) => layer.stroke = v),
          _Colors(editor, layer.outline, (c) {
            layer.outline = c!;
            if (layer.stroke == 0) layer.stroke = .14;
          }),
        ],
      ),
      Panel.label => _Colors(editor, layer!.box, (c) => layer.box = c, none: true),
      Panel.size => _slider(tr('Size', 'Taille'), layer!.size, 20, 260, (v) => layer.size = v),
      Panel.look => Column(
        children: [
          _slider(tr('Rounding', 'Arrondi'), layer!.round, 0, 1, (v) => layer.round = v),
          _slider(tr('Opacity', 'Opacité'), layer.opacity, .1, 1, (v) => layer.opacity = v),
        ],
      ),
      Panel.trim => _trim(shot!),
      Panel.filter => _strip(100, [
        for (final MapEntry(key: id, value: (en, fr, _)) in filters.entries)
          _Choice(
            selected: (layer?.filter ?? shot?.filter) == id,
            label: tr(en, fr),
            onTap: () => editor.commit(() => layer != null ? layer.filter = id : shot?.filter = id),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: ColorFiltered(
                colorFilter: colorFilter(id) ?? const ColorFilter.mode(Colors.transparent, BlendMode.dst),
                child: Image(
                  image: thumb((layer?.path ?? shot?.path)!, 160),
                  width: 56,
                  height: 56,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.square(dimension: 56),
                ),
              ),
            ),
          ),
      ]),
    };
  }

  Widget _strip(double height, List<Widget> children) => SizedBox(
    height: height,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      children: children,
    ),
  );

  Widget _slider(String label, double value, double min, double max, void Function(double) set) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(
      children: [
        SizedBox(
          width: 84,
          child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            semanticFormatterCallback: (v) => '${((v - min) / (max - min) * 100).round()} %',
            onChanged: (v) => editor.preview(() => set(v)),
            onChangeEnd: (_) => editor.commit(),
          ),
        ),
      ],
    ),
  );
}

class _Tool extends StatelessWidget {
  const _Tool(this.icon, this.label, {required this.open, required this.onTap});
  final IconData icon;
  final String label;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = open ? cs.primary : cs.onSurface;
    return Semantics(
      button: true,
      selected: open,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 70, minHeight: 58),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: color),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({required this.selected, required this.onTap, required this.child, this.label});
  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(width: 2, color: selected ? cs.primary : Colors.transparent),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              child,
              if (label case final label?) ...[
                const SizedBox(height: 6),
                Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Swatches, any other color through three sliders, or one picked on the page.
class _Colors extends StatefulWidget {
  const _Colors(this.editor, this.value, this.set, {this.none = false});
  final EditorState editor;
  final int? value;
  final void Function(int?) set;

  /// Offers "no color" too.
  final bool none;

  @override
  State<_Colors> createState() => _ColorsState();
}

class _ColorsState extends State<_Colors> {
  /// The mixer's position, or null while it's closed. Kept as HSV: a grey would lose its hue.
  HSVColor? _mix;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final mix = _mix;
    return Column(
      children: [
        if (mix != null) ...[
          _channel(tr('Hue', 'Teinte'), mix.hue / 360, [
            for (var h = 0; h <= 360; h += 60) HSVColor.fromAHSV(1, h.toDouble(), 1, 1).toColor(),
          ], (v) => mix.withHue(v * 360)),
          _channel(tr('Intensity', 'Intensité'), mix.saturation, [
            mix.withSaturation(0).toColor(),
            mix.withSaturation(1).toColor(),
          ], mix.withSaturation),
          _channel(tr('Lightness', 'Luminosité'), mix.value, [Colors.black, mix.withValue(1).toColor()], mix.withValue),
        ],
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            children: [
              IconButton(
                tooltip: tr('Mix a color', 'Composer une couleur'),
                isSelected: mix != null,
                onPressed: () =>
                    setState(() => _mix = mix == null ? HSVColor.fromColor(Color(widget.value ?? 0xFFE5322D)) : null),
                icon: const Icon(Icons.tune_rounded),
              ),
              IconButton(
                tooltip: tr('Pick from the picture', "Prendre sur l'image"),
                onPressed: () => widget.editor.pickColor((c) {
                  if (mounted) setState(() => _mix = null);
                  widget.set(c);
                }),
                icon: const Icon(Icons.colorize_rounded),
              ),
              if (widget.none)
                IconButton(
                  tooltip: tr('None', 'Aucune'),
                  isSelected: widget.value == null,
                  onPressed: () => widget.editor.commit(() => widget.set(null)),
                  icon: const Icon(Icons.block_rounded),
                ),
              for (final color in _colors)
                Semantics(
                  button: true,
                  selected: color == widget.value,
                  label: tr('Color', 'Couleur'),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      setState(() => _mix = null);
                      widget.editor.commit(() => widget.set(color));
                    },
                    child: Container(
                      width: 36,
                      margin: const EdgeInsets.symmetric(horizontal: 5, vertical: 8),
                      decoration: BoxDecoration(
                        color: Color(color),
                        shape: BoxShape.circle,
                        border: Border.all(
                          width: color == widget.value ? 4 : 1,
                          color: color == widget.value ? cs.primary : cs.outline,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _channel(String label, double value, List<Color> colors, HSVColor Function(double) change) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(
      children: [
        SizedBox(
          width: 84,
          child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
        Expanded(
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                height: 12,
                margin: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  gradient: LinearGradient(colors: colors),
                ),
              ),
              SliderTheme(
                data: SliderTheme.of(context)
                    .copyWith(activeTrackColor: Colors.transparent, inactiveTrackColor: Colors.transparent),
                child: Slider(
                  value: value.clamp(0, 1),
                  onChanged: (v) {
                    final next = change(v);
                    setState(() => _mix = next);
                    widget.editor.preview(() => widget.set(next.toColor().toARGB32()));
                  },
                  onChangeEnd: (_) => widget.editor.commit(),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
