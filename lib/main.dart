import 'dart:async';

import 'package:flutter/material.dart';

import 'editor.dart';
import 'meme.dart';
import 'online.dart';
import 'store.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerLicenses();
  await store.load((await Phone.channel.invokeMethod<String>('dir'))!);
  runApp(const MemerApp());
  unawaited(store.refresh());
}

class MemerApp extends StatelessWidget {
  const MemerApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Memer',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(Brightness.light),
    darkTheme: buildTheme(Brightness.dark),
    home: const Home(),
  );
}

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    Phone.channel.setMethodCallHandler((call) async {
      if (call.method == 'shared') await _receive();
      if (call.method == 'opening' && mounted) say(context, tr('Opening…', 'Ouverture…'));
      if (call.method == 'opened' && mounted) ScaffoldMessenger.of(context).clearSnackBars();
      if (call.method == 'progress') Phone.progress.value = call.arguments as double;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _receive());
  }

  Future<void> _receive() async {
    final paths = await attempt(context, Phone.takeShared, unreadable);
    if (paths == null || paths.isEmpty || !mounted) return;
    // The meme being edited is already saved: go back home, then open the new one.
    Navigator.popUntil(context, (route) => route.isFirst);
    await _start(paths);
  }

  /// One picture starts a classic meme, several a collage with as many cells.
  Future<void> _start(List<String> paths) async {
    if (paths.isEmpty) return;
    final failure = Online.has(paths.first) ? unreachable : unreadable;
    final shots = await attempt(context, () => Future.wait(paths.map(shotFor)), failure);
    if (shots == null || !mounted) return;
    final style = shots.length == 1
        ? styles.first
        : styles.firstWhere((s) => s.collage && s.cells.length >= shots.length, orElse: () => styles.last);
    await _open(Meme.of(style, shots: shots));
  }

  Future<void> _open(Meme meme) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => Editor(meme: meme)));

  Future<void> _from(Future<List<String>> Function() source) async {
    final paths = await attempt(context, source, unreadable);
    if (paths != null && mounted) await _start(paths);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: IndexedStack(index: _tab, children: [_create(), _templates(), _mine()]),
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: _tab,
      onDestinationSelected: (tab) => setState(() => _tab = tab),
      destinations: [
        NavigationDestination(icon: const Icon(Icons.add_box_rounded), label: tr('Create', 'Créer')),
        NavigationDestination(icon: const Icon(Icons.image_search_rounded), label: tr('Templates', 'Modèles')),
        NavigationDestination(icon: const Icon(Icons.collections_rounded), label: tr('My memes', 'Mes mèmes')),
      ],
    ),
  );

  Widget _title(String text, {Widget? action}) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 14, 8, 12),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontFamily: 'Archivo Wide', fontWeight: FontWeight.w800, fontSize: 30, height: 1.1),
          ),
        ),
        SizedBox(height: 48, child: action),
      ],
    ),
  );

  Widget _create() => ListView(
    children: [
      _title(
        'Memer',
        action: IconButton(
          tooltip: tr('About', 'À propos'),
          onPressed: _about,
          icon: const Icon(Icons.info_outline_rounded),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: SourceButtons(onGallery: () => _from(() => Phone.pick(max: 9)), onCamera: () => _from(Phone.camera)),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
        child: ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            final memes = store.presented;
            return Masonry(
              columns: MediaQuery.sizeOf(context).width > 640 ? 4 : 2,
              weights: [for (final meme in memes) 1 / aspectOf(meme) + .16],
              children: [
                for (final meme in memes)
                  _Framed(
                    key: ValueKey(meme.id),
                    label: meme.style.name,
                    onTap: () => _open(Meme.of(meme.style)),
                    child: MemePreview(meme),
                  ),
              ],
            );
          },
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Text(tr('Collages', 'Collages'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
      ),
      SizedBox(
        height: 72,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          children: [
            for (final style in styles.where((s) => s.collage))
              Semantics(
                button: true,
                label: tr('Collage of ${style.cells.length} photos', 'Collage de ${style.cells.length} photos'),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _open(Meme.of(style)),
                  child: Padding(padding: const EdgeInsets.all(8), child: StyleSketch(style)),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 24),
    ],
  );

  Widget _templates() => TemplateGrid(
    onPick: (template) => _start([template.path]),
    header: _title(
      tr('Templates', 'Modèles'),
      action: IconButton(
        tooltip: tr('Add a picture', 'Ajouter une image'),
        icon: const Icon(Icons.add_photo_alternate_rounded),
        onPressed: () async {
          final paths = await attempt(context, Phone.pick, unreadable);
          if (paths != null && paths.isNotEmpty && mounted) await keepTemplate(context, paths.first);
        },
      ),
    ),
  );

  Widget _mine() => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final cs = Theme.of(context).colorScheme;
      final width = MediaQuery.sizeOf(context).width;
      return CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _title(tr('My memes', 'Mes mèmes'))),
          if (store.memes.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr(
                        'Everything you make is kept here, and stays editable.',
                        'Tout ce que tu crées est gardé ici, et reste modifiable.',
                      ),
                      style: TextStyle(color: cs.onSurfaceVariant, fontSize: 16, height: 1.4),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => setState(() => _tab = 0),
                      child: Text(tr('Make a first meme', 'Faire un premier mème')),
                    ),
                  ],
                ),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: width > 640 ? 4 : 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
              ),
              itemCount: store.memes.length,
              itemBuilder: (context, i) => _mineTile(cs, store.memes[i]),
            ),
          ),
        ],
      );
    },
  );

  Widget _mineTile(ColorScheme cs, Meme meme) {
    final text = meme.layers.where((l) => l.text.isNotEmpty).firstOrNull?.text ?? meme.style.name;
    return Material(
      key: ValueKey(meme.id),
      color: cs.surfaceContainer,
      borderRadius: BorderRadius.circular(4),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.file(
            store.thumbnail(meme),
            fit: BoxFit.contain,
            // Not drawn yet when the app was killed while editing.
            errorBuilder: (_, _, _) => Center(child: MemePreview(meme)),
          ),
          Semantics(
            button: true,
            label: text,
            child: InkWell(onTap: () => _open(Meme.fromJson(meme.toJson()))),
          ),
          if (meme.moving.isNotEmpty)
            const Align(
              alignment: Alignment.bottomLeft,
              child: Padding(
                padding: EdgeInsets.all(8),
                child: Icon(
                  Icons.play_circle_rounded,
                  color: Colors.white,
                  shadows: [Shadow(blurRadius: 6, color: Colors.black)],
                ),
              ),
            ),
          Align(
            alignment: Alignment.topRight,
            child: PopupMenuButton<VoidCallback>(
              tooltip: tr('Options', 'Options'),
              onSelected: (action) => action(),
              icon: const Icon(
                Icons.more_vert_rounded,
                color: Colors.white,
                shadows: [Shadow(blurRadius: 6, color: Colors.black)],
              ),
              itemBuilder: (_) => [
                PopupMenuItem(value: () => shareMeme(context, meme), child: Text(tr('Share', 'Partager'))),
                PopupMenuItem(value: () => store.duplicate(meme), child: Text(tr('Duplicate', 'Dupliquer'))),
                PopupMenuItem(value: () => _delete(meme), child: Text(tr('Delete', 'Supprimer'))),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _delete(Meme meme) async {
    await store.delete(meme);
    if (!mounted) return;
    say(
      context,
      tr('Meme deleted', 'Mème supprimé'),
      action: tr('Undo', 'Annuler'),
      onAction: () => store.save(meme, thumb: true),
    );
  }

  Future<void> _about() async {
    final version = await Phone.version();
    if (!mounted) return;
    showAboutDialog(
      context: context,
      applicationName: 'Memer',
      applicationVersion: version,
      children: [
        Text(
          tr(
            'Free, no watermark. Your pictures and videos never leave this phone unless you share them.\n\n'
                'The memes are downloaded from imgflip.com and memegen.link and belong to their authors. The photo search '
                'sends your words to openverse.org; the license is under each photo. The paintings are in '
                'the public domain (files from Wikimedia Commons).',
            'Gratuit, sans filigrane. Tes images et tes vidéos ne quittent ce téléphone que si tu les partages.\n\n'
                'Les mèmes sont téléchargés depuis imgflip.com et memegen.link et appartiennent à leurs auteurs. La '
                'recherche de photos envoie tes mots à openverse.org ; la licence est sous chaque photo. Les '
                'tableaux sont dans le domaine public (fichiers de Wikimedia Commons).',
          ),
        ),
      ],
    );
  }
}

/// A picture hung on the wall, with its title below.
class _Framed extends StatelessWidget {
  const _Framed({super.key, required this.label, required this.onTap, required this.child});
  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
            ),
            child: ClipRRect(borderRadius: BorderRadius.circular(4), child: child),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 4),
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
          ),
        ],
      ),
    ),
  );
}
