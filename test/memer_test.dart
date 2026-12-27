import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memer/editor.dart';
import 'package:memer/examples.dart';
import 'package:memer/meme.dart';
import 'package:memer/online.dart';
import 'package:memer/photos.dart';
import 'package:memer/render.dart';
import 'package:memer/store.dart';
import 'package:memer/ui.dart';

Meme make(String style, {List<Shot?>? shots}) =>
    Meme.of(Style.byId(style), shots: shots ?? [Shot('assets/art/wave.jpg', 1280 / 860)]);

/// Drawing and writing files happen outside the test's fake clock: lets both advance until [done].
Future<void> settle(WidgetTester tester, [bool Function()? done]) async {
  for (var i = 0; i < 600; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await tester.pump(const Duration(milliseconds: 50));
    if (i > 5 && (done?.call() ?? true)) return;
  }
  fail('Nothing happened');
}

/// Waits for every write asked so far: they are done in order, so this deletion of nothing comes last.
Future<void> written(WidgetTester tester) async {
  var done = false;
  store.delete(Meme.of(styles.first)).then((_) => done = true).ignore();
  await settle(tester, () => done);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];
  late Directory dir;

  setUp(() {
    calls.clear();
    store = Store();
    dir = Directory.systemTemp.createTempSync('memer');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(Phone.channel, (
      call,
    ) async {
      calls.add(call);
      return switch (call.method) {
        'export' => call.arguments['path'] ?? 'content://saved',
        'exportVideo' => 'content://saved',
        'play' => {'id': 7, 'turns': 0},
        _ => null,
      };
    });
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('every style and example survives being saved and read back', () {
    for (final meme in [...styles.map(Meme.of), ...examples]) {
      final json = jsonEncode(meme.toJson());
      expect(jsonEncode(Meme.fromJson(jsonDecode(json)).toJson()), json, reason: meme.styleId);
    }
    expect(styles.map((s) => s.id).toSet(), hasLength(styles.length));
  });

  test('a video keeps its cut and its sound, and older memes still open', () {
    final cut = Shot('a.mp4', 1, length: 5000, from: 1000, to: 3000, sound: true);
    final again = Shot.fromJson(jsonDecode(jsonEncode(cut.toJson())));
    expect((again.length, again.from, again.to, again.sound), (5000, 1000, 3000, true));
    expect(Shot.fromJson(jsonDecode(jsonEncode(Shot('a.jpg', 1).toJson()))).moving, isFalse);
    expect(Shot('a.jpg', 1).toJson(), isNot(contains('length')));
  });

  test('one video is heard at a time, the longest gives its length', () {
    Shot video(int to, {bool? sound}) => Shot('$to.mp4', 1, length: 9000, to: to, sound: sound);
    final meme = make('grid-2-2', shots: [video(2000), video(5000, sound: true), null, video(3000, sound: true)]);
    expect(
      [meme.moving, meme.length, meme.heard],
      [
        [0, 1, 3],
        5000,
        1,
      ],
    );
    meme.hear(3);
    expect(meme.shots.map((s) => s?.sound), [null, false, null, true]);
    meme.hear(null);
    expect(meme.heard, isNull);
    // A video without a cell in this style neither plays nor counts.
    meme.restyle(Style.byId('classic'));
    expect(
      [meme.moving, meme.length],
      [
        [0],
        2000,
      ],
    );
  });

  testWidgets('a meme that moves leaves holes for its videos', (tester) async {
    await tester.runAsync(() async {
      final meme = make('grid-2h', shots: [Shot('assets/art/wave.jpg', 1), Shot('x.mp4', 2, length: 900, flip: true)])
        ..shots[1]!.dx = .5;
      final (page, clips) = await renderMoving(meme, gif: false);
      final plan = Plan(meme);
      expect((page.width, page.height), (1080, 1080));
      final data = (await page.toByteData())!;
      int alpha(Offset at) => data.getUint8(((at.dy * 1.08).round() * 1080 + (at.dx * 1.08).round()) * 4 + 3);
      expect(plan.cells.map((c) => alpha(c.center)), [255, 0]);
      expect(alpha(const Offset(4, 4)), 255);
      final [left, top, right, bottom] = clips.single['cover']! as List<double>;
      final cell = plan.cells[1];
      expect(Rect.fromLTRB(left, top, right, bottom).inflate(.001).contains(cell.center / 1000), isTrue);
      // Mirrored: what was hidden on the left is hidden on the right.
      final cover = meme.shot(1)!.cover(cell);
      expect(right * 1000 - cell.right, closeTo(cell.left - cover.left, .01));
      for (final gif in [true, false]) {
        meme.ratio = 9 / 21;
        final (tall, _) = await renderMoving(meme, gif: gif);
        expect((tall.width.isEven, tall.height <= (gif ? 855 : 1921)), (true, true));
      }
    });
  });

  testWidgets('without a connection, the paintings remain and nothing breaks', (tester) async {
    // Every request fails in tests.
    await tester.runAsync(() async {
      await store.load(dir.path);
      await store.refresh();
      expect([store.offline, store.popular, store.presented], [true, isEmpty, examples]);
      expect(store.templates, hasLength(paintings.length));
      final list = {
        'data': {
          'memes': [
            {'url': 'https://i.imgflip.com/1bij.jpg', 'name': ' One '},
            {'url': 'http://elsewhere/2.jpg', 'name': 'Two'},
          ],
        },
      };
      File('${dir.path}/online/memes.json').writeAsStringSync(jsonEncode(list));
      final others = [
        {'blank': 'https://api.memegen.link/images/one.jpg', 'name': 'ONE!', 'keywords': <String>[]},
        {
          'blank': 'https://api.memegen.link/images/1bij.jpg',
          'name': 'Sweet Brown',
          'keywords': ['No Time'],
        },
      ];
      File('${dir.path}/online/memegen.json').writeAsStringSync(jsonEncode(others));
      await store.load(dir.path);
      expect(store.popular.map((t) => (t.path, t.name, t.own)), [
        ('https://i.imgflip.com/1bij.jpg', 'One', false),
        ('https://api.memegen.link/images/1bij.jpg', 'Sweet Brown', false),
      ]);
      expect(store.templates.where((t) => t.matches('no time')), hasLength(1));
      expect(store.popular.map((t) => Online.file(t.path).path).toSet(), hasLength(2));
      for (final url in ['https://x/..', 'https://x/', 'https://x/%2e%2e%2fmemes%2fa.json', 'https://x/a%5cb.jpg']) {
        expect(() => Online.file(url), throwsFormatException, reason: url);
      }
    });
    expect(famous.map((m) => m.styleId), examples.map((m) => m.styleId));
  });

  test('photos found online come with their credit', () {
    Map<String, Object?> photo(String url, {String? by, String license = 'by-sa'}) => {
      'title': null, 'creator': by, 'license': license, 'url': url, 'thumbnail': 'https://x/t/', //
    };
    final results = [
      photo('https://x/1.jpg', by: 'Ana'),
      photo('https://x/2.jpg', license: 'cc0'),
      photo('http://x/3.jpg'),
      {'title': 'no address'},
    ];
    final found = Online.readPhotos(jsonEncode({'results': results}));
    expect(found.map((p) => p.credit), ['CC BY-SA, Ana', tr('free of rights', 'libre de droits')]);
  });

  testWidgets('pages of photos follow each other', (tester) async {
    Photo photo(int i) => (title: 'Photo $i', credit: 'CC BY', url: 'https://x/$i.jpg', thumb: 'https://x/$i');
    Online.found[('dog', 1)] = [photo(1), photo(2)];
    Online.found[('dog', 2)] = [photo(3)];
    Online.found[('dog', 3)] = [];
    addTearDown(Online.found.clear);
    final results = PhotoResults('dog', key: const ValueKey('dog'), onPick: (_) {});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CustomScrollView(slivers: [results])),
      ),
    );
    await tester.pump();
    final more = find.text(tr('More photos', 'Plus de photos'));
    expect(find.textContaining('Photo '), findsNWidgets(2));
    await tester.tap(more);
    await tester.pump();
    expect(find.textContaining('Photo '), findsNWidgets(3));
    await tester.ensureVisible(more);
    await tester.tap(more);
    await tester.pump();
    expect(more, findsNothing);
  });

  testWidgets('photos are only searched online when asked', (tester) async {
    await tester.runAsync(() => store.load(dir.path));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TemplateGrid(onPick: (_) {})),
      ),
    );
    await tester.enterText(find.byType(TextField), 'zzz ');
    await tester.pump();
    expect(find.byType(PhotoResults), findsNothing);
    await tester.tap(find.text(tr('Search photos online', 'Chercher des photos en ligne')));
    // Every request fails in tests: the search says so and can be tried again.
    await settle(tester, () => find.text(tr('Try again', 'Réessayer')).evaluate().isNotEmpty);
    await tester.enterText(find.byType(TextField), 'zz');
    await tester.pump();
    expect(find.byType(PhotoResults), findsNothing);
  });

  test('the page follows its picture, or the chosen format', () {
    final meme = make('classic');
    expect(Plan(meme).height, closeTo(1000 * 860 / 1280, .01));
    meme.ratio = 9 / 16;
    expect(Plan(meme).height, closeTo(1000 * 16 / 9, .01));
  });

  test('a caption above makes the page taller, and only once written', () {
    final meme = make('caption');
    final bare = Plan(meme);
    expect(bare.area.top, 0);
    meme.layers.first.text = 'Quand tu';
    final one = Plan(meme);
    expect(one.height, greaterThan(bare.height));
    expect(one.area.height, bare.area.height);
    meme.layers.first.text = 'Quand tu\ntu\ntu';
    expect(Plan(meme).height, greaterThan(one.height));
    expect(Plan(meme).of(meme.layers.first)!.rect.bottom, lessThan(Plan(meme).area.top));
  });

  test('changing style keeps the words and the pictures', () {
    final meme = make('classic');
    meme.layers[0].text = 'haut';
    meme.layers[1].text = 'bas';
    meme.layers.add(Layer(text: 'libre'));
    meme.restyle(Style.byId('caption'));
    expect(meme.layers.map((l) => l.text), ['haut\nbas', 'libre']);
    meme.restyle(Style.byId('grid-2-2'));
    expect(meme.layers.map((l) => l.text), ['haut\nbas', 'libre']);
    expect(meme.shot(0)!.path, 'assets/art/wave.jpg');
    expect(meme.shot(3), isNull);
  });

  test('a picture always covers its cell', () {
    for (final aspect in [.3, 1.0, 3.0]) {
      for (final zoom in [1.0, 2.5]) {
        for (final d in [-1.0, 0.0, 1.0]) {
          for (final cell in const [Rect.fromLTWH(10, 20, 300, 100), Rect.fromLTWH(0, 0, 100, 400)]) {
            final cover = Shot('', aspect, zoom: zoom, dx: d, dy: d).cover(cell).inflate(.001);
            expect(cover.contains(cell.topLeft) && cover.contains(cell.bottomRight), isTrue);
            expect(cover.width / cover.height, closeTo(aspect, .01));
          }
        }
      }
    }
  });

  test('templates are found without accents or case', () {
    expect(paintings.where((t) => t.matches('COURBET')), hasLength(1));
    expect(const Template('x', 'Le Désespéré').matches('desespere'), isTrue);
    for (final painting in paintings) {
      expect(File(painting.path).existsSync(), isTrue, reason: painting.path);
    }
  });

  testWidgets('the exported image has the pixels of the picture and no hint', (tester) async {
    await tester.runAsync(() async {
      final meme = make('classic');
      final image = await renderMeme(meme);
      expect((image.width, image.height), (1280, 860));
      Future<List<int>> pixels(ui.Image i) async => (await i.toByteData())!.buffer.asUint8List();
      final bare = await pixels(image);
      final original = await pixels(await decode('assets/art/wave.jpg'));
      var off = 0;
      for (var i = 0; i < bare.length; i++) {
        off += (bare[i] - original[i]).abs();
      }
      expect(off / bare.length, lessThan(2));
      meme.layers.first.text = 'texte';
      expect(await pixels(await renderMeme(meme)), isNot(equals(bare)));
    });
  });

  testWidgets('memes are kept, and only unused pictures are deleted', (tester) async {
    await tester.runAsync(() async {
      File photo(String name) => File('${dir.path}/photos/$name')..createSync(recursive: true);
      final path = Directory('${dir.path}/photos').path;
      photo('used.jpg');
      photo('kept.jpg');
      photo('orphan.jpg');
      // As listed by the system, whatever its separators.
      Directory(path).listSync();
      String real(String name) =>
          Directory(path).listSync().map((f) => f.path).firstWhere((p) => p.endsWith(name), orElse: () => name);

      final first = Store();
      final used = real('used.jpg'), kept = real('kept.jpg'), orphan = real('orphan.jpg');
      final meme = make('classic', shots: [Shot(used, 1)]);
      final library = {
        'own': [
          {'path': kept, 'name': 'Chat'},
        ],
        'favorites': <String>[],
      };
      File('${dir.path}/library.json').writeAsStringSync(jsonEncode(library));
      Directory('${dir.path}/memes').createSync();
      File('${dir.path}/memes/${meme.id}.json').writeAsStringSync(jsonEncode(meme.toJson()));
      await first.load(dir.path);
      expect(first.memes.single.id, meme.id);
      expect([used, kept, orphan].map((p) => File(p).existsSync()), [true, true, false]);

      // A video goes with its still picture.
      photo('v.mp4');
      photo('v.mp4.jpg');
      photo('old.mp4.jpg');
      final video = real('v.mp4');
      await first.save(make('classic', shots: [Shot(video, 1, length: 1000)]));
      await Store().load(dir.path);
      expect([video, '$video.jpg', real('old.mp4.jpg')].map((p) => File(p).existsSync()), [true, true, false]);
      await first.delete(first.memes.first);

      await first.duplicate(first.memes.single);
      await first.delete(meme);
      final again = Store();
      await again.load(dir.path);
      expect(again.memes, hasLength(1));
      expect(again.memes.single.id, isNot(meme.id));

      // One damaged file: nothing may be cleaned up.
      File('${dir.path}/memes/broken.json').writeAsStringSync('{');
      photo('orphan.jpg');
      await Store().load(dir.path);
      expect(File(orphan).existsSync(), isTrue);
    });
  });

  testWidgets('write, undo, redo, save', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => store.load(dir.path));
    final meme = make('classic');
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Editor(meme: meme),
      ),
    );
    await settle(tester);
    final editor = tester.state<EditorState>(find.byType(Editor));
    await tester.tap(find.text(tr('Text', 'Texte')));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'salut');
    await tester.tap(find.byIcon(Icons.check_rounded));
    await settle(tester);
    expect(editor.meme.layers.last.text, 'salut');
    expect(store.memes.single.layers.last.text, 'salut');

    await tester.tap(find.byIcon(Icons.undo_rounded));
    await settle(tester);
    expect(editor.meme.layers, hasLength(2));
    await tester.tap(find.byIcon(Icons.redo_rounded));
    await settle(tester);
    expect(editor.meme.layers.last.text, 'salut');

    // A free text left empty disappears.
    await tester.tap(find.text(tr('Text', 'Texte')));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.check_rounded));
    await settle(tester);
    expect(editor.meme.layers, hasLength(3));

    await tester.tap(find.text(tr('Save', 'Enregistrer')));
    await settle(tester, () => calls.any((c) => c.method == 'export'));
    final export = calls.lastWhere((c) => c.method == 'export').arguments as Map;
    expect((export['gallery'], export['width']), (true, 1280));
    expect((export['pixels'] as Uint8List).length, (export['width'] as int) * (export['height'] as int) * 4);
    await written(tester);
  });

  testWidgets('a video plays in the editor, and is saved as asked', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => store.load(dir.path));
    final meme = make('classic', shots: [Shot('x.mp4', 1.5, length: 20000, sound: true)]);
    await tester.pumpWidget(MaterialApp(home: Editor(meme: meme)));
    await settle(tester, () => find.byType(Texture).evaluate().isNotEmpty);
    expect(calls.lastWhere((c) => c.method == 'tune').arguments, {'id': 7, 'from': 0, 'to': 20000, 'sound': true});
    await tester.tap(find.byType(Texture), warnIfMissed: false);
    await settle(tester);
    await tester.tap(find.text(tr('Trim', 'Couper')));
    await settle(tester);
    await tester.drag(find.byType(RangeSlider), const Offset(-120, 0));
    await settle(tester);
    expect(meme.shot(0)!.to, lessThan(20000));
    expect(calls.map((c) => c.method), containsAllInOrder(['seek', 'resume']));
    // Too long for a GIF until cut.
    meme.shot(0)!.to = 20000;
    await tester.tap(find.text(tr('Save', 'Enregistrer')));
    await settle(tester);
    await tester.tap(find.text('GIF'));
    await settle(tester);
    expect(calls.where((c) => c.method == 'exportVideo'), isEmpty);
    await tester.tap(find.text(tr('Video', 'Vidéo')));
    await settle(tester, () => calls.any((c) => c.method == 'exportVideo'));
    final sent = calls.lastWhere((c) => c.method == 'exportVideo').arguments as Map;
    expect((sent['gif'], sent['gallery'], sent['sound'], sent['width']), (false, true, 0, 1080));
    // The player leaves its decoder to the export, then comes back.
    await settle(tester, () => find.byType(Texture).evaluate().isNotEmpty);
    expect(calls.map((c) => c.method), containsAllInOrder(['play', 'stop', 'exportVideo', 'play']));
    await written(tester);
  });

  testWidgets('two fingers zoom the picture, or resize and turn the selected text', (tester) async {
    await tester.runAsync(() => store.load(dir.path));
    final meme = make('classic');
    meme.layers.first.text = 'haut';
    await tester.pumpWidget(MaterialApp(home: Editor(meme: meme)));
    final editor = tester.state<EditorState>(find.byType(Editor));
    final middle = tester.getCenter(find.bySemanticsLabel(tr('Your meme', 'Ton mème')));

    Future<void> pinch(Offset from, Offset to) async {
      final a = await tester.startGesture(middle - from), b = await tester.startGesture(middle + from);
      for (var i = 1; i <= 10; i++) {
        final at = Offset.lerp(from, to, i / 10)!;
        await a.moveTo(middle - at);
        await b.moveTo(middle + at);
        await tester.pump();
      }
      await a.up();
      await b.up();
      await tester.pump();
    }

    await pinch(const Offset(40, 0), const Offset(120, 0));
    expect(meme.shot(0)!.zoom, greaterThan(1.8));
    expect(editor.cell, 0);

    final text = meme.layers.first, size = text.size, zoom = meme.shot(0)!.zoom;
    editor.select(layer: text);
    await tester.pump();
    await pinch(const Offset(60, 0), const Offset(60, 60));
    // An eighth of a turn, less what the fingers did before it counted as a gesture.
    expect(text.angle, inInclusiveRange(.35, .79));
    expect(text.size, greaterThan(size * 1.1));
    expect(meme.shot(0)!.zoom, zoom);
    await written(tester);
  });

  testWidgets('a meme saved as it is appears in My memes', (tester) async {
    await tester.runAsync(() => store.load(dir.path));
    final meme = make('classic');
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(MaterialPageRoute<void>(builder: (_) => Editor(meme: meme))).ignore();
    await settle(tester);
    await tester.tap(find.text(tr('Save', 'Enregistrer')));
    await settle(tester, () => calls.any((c) => c.method == 'export'));
    expect(store.memes, isEmpty);
    navigator.pop();
    await settle(tester, () => calls.where((c) => c.method == 'export').length == 2);
    expect(store.memes.single.id, meme.id);
    await written(tester);
  });
}
