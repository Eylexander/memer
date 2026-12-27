import 'meme.dart';

/// The home screen shows each style as a finished meme. These need no connection. Shapes are those of the files in assets/art.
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

Shot _meme(String file, double aspect, {double zoom = 1, double dx = 0, double dy = 0}) =>
    Shot('https://i.imgflip.com/$file', aspect, zoom: zoom, dx: dx, dy: dy);

/// The same with famous memes, downloaded rather than shipped: their pictures aren't free. In the order of [examples].
final List<Meme> famous = [
  _example(
    'classic',
    [_meme('1bij.jpg', 568 / 335)],
    [tr('One does not simply', 'On ne fait pas'), tr('make just one meme', 'un seul mème')],
  ),
  _example(
    'caption',
    [_meme('1bgw.jpg', 552 / 414)],
    [tr('When they say “it works on my machine”', 'Quand on te dit « chez moi ça marche »')],
  ),
  _example(
    'choice',
    [_meme('30b1gx.jpg', 1, zoom: 2, dx: -1, dy: -1), _meme('30b1gx.jpg', 1, zoom: 2, dx: -1, dy: 1)],
    [tr('Paying for a meme maker', 'Payer pour faire des mèmes'), tr('Making memes', 'Faire des mèmes')],
  ),
  _example(
    'versus',
    [_meme('43a45p.png', 937 / 720, dx: -1), _meme('43a45p.png', 937 / 720, dx: 1)],
    [tr('Me on Friday', 'Moi le vendredi'), tr('Me on Monday', 'Moi le lundi')],
  ),
  _example(
    'poster',
    [_meme('wxica.jpg', 580 / 282, zoom: 1.02)],
    [tr('Calm', 'Calme'), tr('A plan for every situation', 'Un plan pour chaque situation')],
  ),
  _example(
    'steps',
    // The right half of four panels stacked.
    [
      for (final dy in [-.96, -.32, .32, .96]) _meme('1jwhww.jpg', 857 / 1202, zoom: 2.05, dx: 1, dy: dy),
    ],
    [
      tr('Asking a friend', 'Demander à un ami'),
      tr('Searching online', 'Chercher en ligne'),
      tr('Reading the manual', 'Lire la notice'),
      tr('Off and on again', 'Éteindre et rallumer'),
    ],
  ),
  Meme.of(Style.byId('free'))
    ..layers = [
      Layer(path: 'https://i.imgflip.com/1h7in3.jpg', aspect: 702 / 395, x: .52, y: .6, width: 900, angle: .03),
      Layer(
        text: tr("Can't be late\nif you don't go", "Pas en retard\nsi t'y vas pas"),
        x: .45,
        y: .2,
        width: 860,
        size: 84,
        angle: -.06,
        font: 'Permanent Marker',
        stroke: 0,
        box: 0xFF2A3FBF, //
      ),
    ],
];
