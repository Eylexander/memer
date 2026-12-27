import 'meme.dart';

/// The home screen shows each style as a finished meme. Shapes are those of the files in assets/art.
Shot _art(String id, double aspect, {double zoom = 1, double dx = 0, double dy = 0}) =>
    Shot('assets/art/$id.jpg', aspect, zoom: zoom, dx: dx, dy: dy);

Meme _example(String style, List<Shot> shots, List<String> texts) {
  final meme = Meme.of(Style.byId(style), shots: shots);
  for (final (i, text) in texts.indexed) {
    meme.layers[i].text = text;
  }
  return meme;
}

final List<Meme> examples = [
  _example(
    'classic',
    [_art('ducreux', 1103 / 1400)],
    [tr('You said five minutes', "T'avais dit cinq minutes"), tr('That was in 1793', "C'était en 1793")],
  ),
  _example(
    'caption',
    [_art('scream', 1128 / 1400)],
    [tr('When the teacher says “take out a sheet of paper”', 'Quand le prof dit « sortez une feuille »')],
  ),
  _example(
    'choice',
    [_art('desperate', 1280 / 1048), _art('cavalier', 1149 / 1400, zoom: 1.5, dy: -.75, dx: -.1)],
    [
      tr('Answering the message', 'Répondre au message'),
      tr('Thinking I answered the message', "Penser que j'ai répondu au message"),
    ],
  ),
  _example(
    'versus',
    [_art('pearl', 1182 / 1400, zoom: 1.15, dx: -.3), _art('duchess', 1064 / 1400, dy: -.6)],
    [tr('Profile photo', 'Photo de profil'), tr('ID photo', "Photo d'identité")],
  ),
  _example(
    'poster',
    [_art('wanderer', 1091 / 1400)],
    [tr('Signal', 'Réseau'), tr('One bar. Finally.', 'Une barre. Enfin.')],
  ),
  _example(
    'steps',
    [
      _art('desperate', 1280 / 1048),
      _art('yawn', 1077 / 1400, dy: -.75),
      _art('cavalier', 1149 / 1400, dy: -.75),
      _art('scream', 1128 / 1400, dy: .75),
    ],
    [
      tr('Monday', 'Lundi'),
      tr('Wednesday', 'Mercredi'),
      tr('Friday', 'Vendredi'),
      tr('Sunday, 8 pm', 'Dimanche, 20 h'),
    ],
  ),
  Meme.of(Style.byId('free'))
    ..layers = [
      Layer(path: 'assets/art/vertumnus.jpg', aspect: 1129 / 1400, x: .56, y: .56, width: 760),
      Layer(
        text: tr('Five a day,\nthey said', 'Cinq fruits et\nlégumes par jour'),
        x: .4,
        y: .2,
        width: 860,
        size: 80,
        angle: -.09,
        font: 'Permanent Marker',
        stroke: 0,
        box: 0xFF2A3FBF, //
      ),
    ],
];
