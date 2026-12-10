import 'dart:convert';

class WordCard {
  WordCard({
    required this.id,
    this.en = '',
    this.tr = '',
    this.ex = '',
    this.note = '',
    this.img,
    this.st = 0,
    this.hard = false,
    this.due = 0,
    this.box = 0,
    this.ok = 0,
    this.bad = 0,
    this.seen = 0,
    this.lvl,
  });

  String id, en, tr, ex, note;
  String? img, lvl;
  int st, due, box, ok, bad, seen;
  bool hard;

  factory WordCard.fromJson(Map<String, dynamic> j) => WordCard(
    id: (j['id'] ?? '').toString(),
    en: (j['en'] ?? j['word'] ?? '').toString(),
    tr: (j['tr'] ?? j['meaning'] ?? '').toString(),
    ex: (j['ex'] ?? j['example'] ?? '').toString(),
    note: (j['note'] ?? '').toString(),
    img: j['img']?.toString(),
    st: (j['st'] ?? 0) as int,
    hard: j['hard'] == true,
    due: (j['due'] ?? 0) as int,
    box: (j['box'] ?? 0) as int,
    ok: (j['ok'] ?? j['reviews'] ?? 0) as int,
    bad: (j['bad'] ?? 0) as int,
    seen: (j['seen'] ?? 0) as int,
    lvl: j['lvl']?.toString(),
  );

  Map<String, dynamic> toJson() => {
    'id': id, 'en': en, 'tr': tr, 'ex': ex, 'note': note,
    if (img != null && img!.isNotEmpty) 'img': img,
    'st': st, 'hard': hard, 'due': due, 'box': box,
    'ok': ok, 'bad': bad, 'seen': seen,
    if (lvl != null && lvl!.isNotEmpty) 'lvl': lvl,
  };
}

class WordDeck {
  WordDeck({required this.id, required this.name, this.cards = const [], this.rev = false, this.bestMin, this.bestT = const {}});
  String id, name;
  List<WordCard> cards;
  bool rev;
  int? bestMin;
  Map<String, int> bestT;

  factory WordDeck.fromJson(Map<String, dynamic> j) => WordDeck(
    id: (j['id'] ?? '').toString(),
    name: (j['name'] ?? '').toString(),
    rev: j['rev'] == true,
    bestMin: j['bestMin'] is num ? (j['bestMin'] as num).toInt() : null,
    bestT: (j['bestT'] is Map ? (j['bestT'] as Map).map((k,v) => MapEntry(k.toString(), (v as num).toInt())) : <String,int>{}),
    cards: (j['cards'] as List? ?? []).map((e) => WordCard.fromJson(Map<String,dynamic>.from(e))).toList(),
  );

  Map<String, dynamic> toJson() => {
    'id': id, 'name': name, 'rev': rev,
    if (bestMin != null) 'bestMin': bestMin,
    if (bestT.isNotEmpty) 'bestT': bestT,
    'cards': cards.map((c) => c.toJson()).toList(),
  };
}

class WordStore {
  WordStore({List<WordDeck>? decks, Map<String,dynamic>? log, Map<String,dynamic>? settings})
      : decks = decks ?? [], log = log ?? {}, settings = settings ?? {};

  List<WordDeck> decks;
  Map<String,dynamic> log;
  Map<String,dynamic> settings;

  factory WordStore.fromJson(Map<String,dynamic> j) {
    final settings = Map<String,dynamic>.from(j)..remove('decks')..remove('log')..remove('rev');
    final ds = (j['decks'] as List? ?? []).map((e) => WordDeck.fromJson(Map<String,dynamic>.from(e))).toList();
    if (j['rev'] == true) {
      for (final d in ds) { d.rev = true; }
    }
    return WordStore(
      decks: ds,
      log: Map<String,dynamic>.from(j['log'] is Map ? j['log'] : {}),
      settings: settings,
    );
  }

  Map<String,dynamic> toJson() => {
    ...settings,
    'decks': decks.map((d) => d.toJson()).toList(),
    'log': log,
  };

  String encode() => jsonEncode(toJson());
}
