import 'package:flutter/material.dart';

import 'meme.dart';
import 'online.dart';
import 'store.dart';
import 'ui.dart';

/// The free photos found online for [query], as a sliver. A new [query] needs a new key.
class PhotoResults extends StatefulWidget {
  const PhotoResults(this.query, {required super.key, required this.onPick});
  final String query;
  final void Function(Template) onPick;

  @override
  State<PhotoResults> createState() => _PhotoResultsState();
}

class _PhotoResultsState extends State<PhotoResults> {
  final List<Photo> _photos = [];
  int _page = 0;
  bool _loading = false, _failed = false, _exhausted = false, _more = true;
  Photo? _taking;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final found = await Online.photos(widget.query, _page + 1);
      _page++;
      _photos.addAll(found);
      _more = found.isNotEmpty;
    } on Exhausted {
      _exhausted = true;
    } catch (_) {
      _failed = true;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _take(Photo photo) async {
    if (_taking != null) return;
    setState(() => _taking = photo);
    final path = await attempt(
      context,
      () async => Phone.import((await Online.take(photo.url)).path),
      tr("This photo couldn't be downloaded.", "Cette photo n'a pas pu être téléchargée."),
    );
    if (!mounted) return;
    setState(() => _taking = null);
    if (path != null) widget.onPick(Template(path, photo.title));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SliverMainAxisGroup(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          sliver: SliverGrid.builder(
            gridDelegate: templateTiles,
            itemCount: _photos.length,
            itemBuilder: (context, i) => _tile(cs, _photos[i]),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            child: Center(
              child: _loading
                  ? const CircularProgressIndicator()
                  : _exhausted
                  ? Text(
                      tr(
                        'No more photo searches for today: the site allows 10 a day. Memes can still be searched.',
                        "Plus de recherche de photos pour aujourd'hui : le site en permet 10 par jour. "
                            'Les mèmes se cherchent toujours.',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: cs.onSurfaceVariant),
                    )
                  : _failed
                  ? Column(
                      children: [
                        Text(
                          tr("The search didn't go through.", "La recherche n'a pas abouti."),
                          style: TextStyle(color: cs.onSurfaceVariant),
                        ),
                        TextButton(onPressed: _load, child: Text(tr('Try again', 'Réessayer'))),
                      ],
                    )
                  : _photos.isEmpty
                  ? Text(
                      tr('No photo found.', 'Aucune photo trouvée. Essaie avec des mots anglais.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: cs.onSurfaceVariant),
                    )
                  : _more
                  ? TextButton(onPressed: _load, child: Text(tr('More photos', 'Plus de photos')))
                  : null,
            ),
          ),
        ),
      ],
    );
  }

  Widget _tile(ColorScheme cs, Photo photo) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Semantics(
          button: true,
          label: photo.title,
          child: Material(
            clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.circular(4),
            color: cs.surfaceContainer,
            child: Ink.image(
              image: ResizeImage(NetworkImage(photo.thumb), width: 480),
              fit: BoxFit.cover,
              onImageError: (_, _) {},
              child: InkWell(
                onTap: () => _take(photo),
                child: photo == _taking ? const Center(child: CircularProgressIndicator()) : null,
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 6),
      Text(
        photo.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
      Text(
        photo.credit,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
      ),
    ],
  );
}
