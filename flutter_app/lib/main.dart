import 'dart:math';
import 'package:flutter/material.dart';

import 'data/flincy_store.dart';

const green = Color(0xFF287653);
const pale = Color(0xFFE4F1E8);
const ink = Color(0xFF17251E);

void main() => runApp(const FlincyApp());

class Flashcard {
  Flashcard(this.id, this.word, this.meaning, {this.example = '', this.due = 0, this.interval = 0, this.ease = 2.5, this.reviews = 0});
  final String id;
  String word, meaning, example;
  int due, interval, reviews;
  double ease;
  Map<String, dynamic> toJson() => {'id': id, 'word': word, 'meaning': meaning, 'example': example, 'due': due, 'interval': interval, 'ease': ease, 'reviews': reviews};
  factory Flashcard.fromJson(Map<String, dynamic> j) => Flashcard(j['id'], j['word'], j['meaning'], example: j['example'] ?? '', due: j['due'] ?? 0, interval: j['interval'] ?? 0, ease: (j['ease'] ?? 2.5).toDouble(), reviews: j['reviews'] ?? 0);
}

class Deck {
  Deck(this.id, this.name, this.description, [this.cards = const []]);
  final String id;
  String name, description;
  List<Flashcard> cards;
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'description': description, 'cards': cards.map((c) => c.toJson()).toList()};
  factory Deck.fromJson(Map<String, dynamic> j) => Deck(j['id'], j['name'], j['description'] ?? '', (j['cards'] as List? ?? []).map((e) => Flashcard.fromJson(Map<String, dynamic>.from(e))).toList());
}

class FlincyApp extends StatefulWidget {
  const FlincyApp({super.key});
  @override State<FlincyApp> createState() => _FlincyAppState();
}
class _FlincyAppState extends State<FlincyApp> {
  bool dark = false;

  @override
  void initState() {
    super.initState();
    _restoreTheme();
  }

  Future<void> _restoreTheme() async {
    try {
      await FlincyStore.instance.initialize().timeout(const Duration(seconds: 12));
      final saved = await FlincyStore.instance.loadDarkMode().timeout(const Duration(seconds: 5));
      if (mounted && saved != null) setState(() => dark = saved);
    } catch (_) {
      // The app remains usable with the default theme if settings cannot load.
    }
  }

  void _toggleTheme() {
    final next = !dark;
    setState(() => dark = next);
    FlincyStore.instance.saveDarkMode(next).catchError((_) {});
  }

  @override Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false, title: 'Flincy', themeMode: dark ? ThemeMode.dark : ThemeMode.light,
    theme: ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: green), scaffoldBackgroundColor: const Color(0xFFF6F7F3), appBarTheme: const AppBarTheme(backgroundColor: Color(0xFFF6F7F3), foregroundColor: ink, elevation: 0)),
    darkTheme: ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: green, brightness: Brightness.dark)),
    home: LibraryScreen(dark: dark, onTheme: _toggleTheme),
  );
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.dark, required this.onTheme});
  final bool dark; final VoidCallback onTheme;
  @override State<LibraryScreen> createState() => _LibraryScreenState();
}
class _LibraryScreenState extends State<LibraryScreen> {
  List<Deck> decks = [];
  bool loading = true;
  String? loadError;
  int page = 0, reviewedToday = 0;
  String get dayKey => DateTime.now().toIso8601String().substring(0, 10);
  int get total => decks.fold(0, (n, d) => n + d.cards.length);
  int get due => decks.fold(0, (n, d) => n + d.cards.where((c) => c.due <= DateTime.now().millisecondsSinceEpoch).length);
  @override void initState() { super.initState(); load(); }

  Future<void> load() async {
    if (mounted) setState(() { loading = true; loadError = null; });
    try {
      final store = FlincyStore.instance;
      await store.initialize().timeout(const Duration(seconds: 12));
      final savedDecks = await store.loadDecks().timeout(const Duration(seconds: 8));
      final savedReviewCount = await store.loadReviewCount(dayKey).timeout(const Duration(seconds: 5));
      decks = savedDecks.map(Deck.fromJson).toList();
      reviewedToday = savedReviewCount;
      if (mounted) setState(() { loading = false; loadError = null; });
    } catch (error) {
      if (mounted) {
        setState(() {
          loading = false;
          loadError = error.toString();
        });
      }
    }
  }

  Future<void> save() async {
    await FlincyStore.instance.saveDecks(decks.map((deck) => deck.toJson()).toList());
  }
  Future<void> createDeck() async {
    final name = TextEditingController(), desc = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: const Text('Create a deck'), content: Column(mainAxisSize: MainAxisSize.min, children: [TextField(controller: name, decoration: const InputDecoration(labelText: 'Deck name')), TextField(controller: desc, decoration: const InputDecoration(labelText: 'Description'))]), actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Create'))]));
    if (ok == true && name.text.trim().isNotEmpty) { setState(() => decks.insert(0, Deck(DateTime.now().microsecondsSinceEpoch.toString(), name.text.trim(), desc.text.trim()))); await save(); }
    name.dispose(); desc.dispose();
  }
  Future<void> openDeck(Deck d) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => DeckPage(deck: d, onChanged: () async { await save(); if (mounted) setState(() {}); })));
    if (mounted) setState(() {});
  }
  Future<void> review() async {
    final cards = decks.expand((d) => d.cards).where((c) => c.due <= DateTime.now().millisecondsSinceEpoch).toList();
    if (cards.isEmpty) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('You are all caught up. Great work!'))); return; }
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ReviewPage(cards: cards, onRate: (card, score) async {
      if (score < 3) { card.interval = 1; card.ease = max(1.3, card.ease - .2); }
      else if (card.interval == 0) { card.interval = 1; }
      else if (card.interval == 1) { card.interval = 3; }
      else { card.interval = (card.interval * card.ease).round(); }
      if (score >= 3) card.ease = max(1.3, card.ease + (0.1 - (5 - score) * (0.08 + (5 - score) * 0.02)));
      card.reviews++; card.due = DateTime.now().add(Duration(days: card.interval)).millisecondsSinceEpoch;
      reviewedToday++;
      await FlincyStore.instance.saveProgress(
        decks.map((deck) => deck.toJson()).toList(),
        dayKey,
        reviewedToday,
      );
    })));
    if (mounted) setState(() {});
  }
  @override Widget build(BuildContext context) {
    if (loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (loadError != null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.storage_rounded, size: 42, color: green),
                const SizedBox(height: 14),
                const Text('Could not load your local data', textAlign: TextAlign.center, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                Text(loadError!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey)),
                const SizedBox(height: 18),
                FilledButton.icon(onPressed: load, icon: const Icon(Icons.refresh), label: const Text('Try again')),
              ],
            ),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Row(children: [Container(width: 34, height: 34, decoration: BoxDecoration(color: green, borderRadius: BorderRadius.circular(11)), child: const Icon(Icons.auto_awesome, color: Colors.white, size: 19)), const SizedBox(width: 10), const Text('flincy', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: -.7))]), actions: [IconButton(onPressed: widget.onTheme, icon: Icon(widget.dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined))]),
      body: IndexedStack(index: page, children: [library(), reviewTab(), insights()]),
      floatingActionButton: page == 0 ? FloatingActionButton.extended(onPressed: createDeck, backgroundColor: green, foregroundColor: Colors.white, icon: const Icon(Icons.add), label: const Text('New deck')) : null,
      bottomNavigationBar: NavigationBar(selectedIndex: page, onDestinationSelected: (v) => setState(() => page = v), destinations: const [NavigationDestination(icon: Icon(Icons.grid_view_rounded), label: 'Library'), NavigationDestination(icon: Icon(Icons.bolt_rounded), label: 'Review'), NavigationDestination(icon: Icon(Icons.insights_rounded), label: 'Insights')]),
    );
  }
  Widget library() => ListView(padding: const EdgeInsets.fromLTRB(20, 10, 20, 100), children: [
    const Text('YOUR LEARNING SPACE', style: TextStyle(color: green, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1.5)),
    const SizedBox(height: 10), const Text('Build a sharper\nvocabulary.', style: TextStyle(fontSize: 32, height: 1.08, fontWeight: FontWeight.w900, letterSpacing: -1.2)),
    const SizedBox(height: 18),
    Container(padding: const EdgeInsets.all(18), decoration: BoxDecoration(color: ink, borderRadius: BorderRadius.circular(22)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('TODAY’S MOMENTUM', style: TextStyle(color: Color(0xFFB7D7C3), fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.4)),
      const SizedBox(height: 8), Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Text('$reviewedToday', style: const TextStyle(color: Colors.white, fontSize: 38, fontWeight: FontWeight.w900)), const Padding(padding: EdgeInsets.only(bottom: 8, left: 7), child: Text('cards reviewed', style: TextStyle(color: Colors.white70))), const Spacer(), const Icon(Icons.local_fire_department, color: Color(0xFFFFC46B), size: 28)]),
      const SizedBox(height: 12), ClipRRect(borderRadius: BorderRadius.circular(20), child: LinearProgressIndicator(value: (reviewedToday / 15).clamp(0, 1), minHeight: 7, backgroundColor: Colors.white24, color: const Color(0xFF9ED9AE))),
      const SizedBox(height: 7), const Text('Daily target · 15 cards', style: TextStyle(color: Colors.white60, fontSize: 11)),
    ])),
    const SizedBox(height: 22), Row(children: [const Text('Your decks', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)), const Spacer(), Text(total.toString() + ' cards', style: const TextStyle(color: Colors.grey, fontSize: 12))]),
    const SizedBox(height: 10),
    ...decks.map((d) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Material(color: Theme.of(context).cardColor, borderRadius: BorderRadius.circular(18), child: InkWell(borderRadius: BorderRadius.circular(18), onTap: () => openDeck(d), child: Padding(padding: const EdgeInsets.all(16), child: Row(children: [
      Container(width: 46, height: 46, decoration: BoxDecoration(color: pale, borderRadius: BorderRadius.circular(14)), child: const Icon(Icons.style_rounded, color: green)),
      const SizedBox(width: 13), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(d.name, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)), const SizedBox(height: 4), Text(d.description.isEmpty ? 'Tap to open this deck' : d.description, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.grey, fontSize: 12))])),
      Text(d.cards.length.toString() + ' cards', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)), const SizedBox(width: 5), const Icon(Icons.chevron_right, color: Colors.grey)
    ])))))),
  ]);
  Widget reviewTab() => ListView(padding: const EdgeInsets.all(20), children: [
    const Text('SMART REVIEW', style: TextStyle(color: green, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1.5)),
    const SizedBox(height: 10), const Text('Remember more.\nRevise less.', style: TextStyle(fontSize: 31, height: 1.08, fontWeight: FontWeight.w900, letterSpacing: -1)),
    const SizedBox(height: 18), Container(padding: const EdgeInsets.all(20), decoration: BoxDecoration(color: pale, borderRadius: BorderRadius.circular(22)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Icon(Icons.bolt, color: green, size: 28), const SizedBox(height: 10), Text(due.toString(), style: const TextStyle(fontSize: 43, fontWeight: FontWeight.w900, color: ink)), const Text('cards ready to review', style: TextStyle(color: ink, fontWeight: FontWeight.w700)), const SizedBox(height: 16),
      SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: due == 0 ? null : review, icon: const Icon(Icons.play_arrow), label: const Text('Start review'), style: FilledButton.styleFrom(backgroundColor: green, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 15))))
    ])),
    const SizedBox(height: 20), const Text('A simple learning loop', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
    info(Icons.visibility_outlined, 'Recall first', 'Try to remember the meaning before revealing it.'),
    info(Icons.tune_rounded, 'Rate honestly', 'Choose Again, Hard, Good or Easy.'),
    info(Icons.calendar_month_outlined, 'Smart intervals', 'Cards return when they are due.'),
  ]);
  Widget insights() => ListView(padding: const EdgeInsets.all(20), children: [
    const Text('YOUR PROGRESS', style: TextStyle(color: green, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1.5)),
    const SizedBox(height: 10), const Text('Small steps.\nReal progress.', style: TextStyle(fontSize: 31, height: 1.08, fontWeight: FontWeight.w900, letterSpacing: -1)),
    const SizedBox(height: 18), GridView.count(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: 2, crossAxisSpacing: 10, mainAxisSpacing: 10, childAspectRatio: 1.45, children: [stat(total.toString(), 'Total cards', Icons.style_outlined), stat(decks.length.toString(), 'Decks created', Icons.folder_open_outlined), stat(reviewedToday.toString(), 'Reviewed today', Icons.check_circle_outline), stat(due.toString(), 'Waiting review', Icons.schedule_outlined)]),
    const SizedBox(height: 20), Card(child: Padding(padding: const EdgeInsets.all(18), child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('A useful rule', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)), SizedBox(height: 8), Text('Short, consistent review sessions usually beat occasional long study sessions. Add a few cards, then return tomorrow.', style: TextStyle(height: 1.5))])))
  ]);
  Widget stat(String value, String label, IconData icon) => Container(padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: Theme.of(context).cardColor, borderRadius: BorderRadius.circular(18)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(icon, color: green), const Spacer(), Text(value, style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900)), Text(label, style: const TextStyle(color: Colors.grey, fontSize: 11))]));
  Widget info(IconData icon, String title, String subtitle) => Padding(padding: const EdgeInsets.only(top: 14), child: Row(children: [Container(width: 42, height: 42, decoration: BoxDecoration(color: pale, borderRadius: BorderRadius.circular(13)), child: Icon(icon, color: green)), const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(fontWeight: FontWeight.w800)), Text(subtitle, style: const TextStyle(color: Colors.grey, fontSize: 12))]))]));
}

class DeckPage extends StatefulWidget {
  const DeckPage({super.key, required this.deck, required this.onChanged});
  final Deck deck; final Future<void> Function() onChanged;
  @override State<DeckPage> createState() => _DeckPageState();
}
class _DeckPageState extends State<DeckPage> {
  Future<void> edit([Flashcard? card]) async {
    final word = TextEditingController(text: card?.word ?? ''), meaning = TextEditingController(text: card?.meaning ?? ''), example = TextEditingController(text: card?.example ?? '');
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: Text(card == null ? 'Add a card' : 'Edit card'), content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [TextField(controller: word, decoration: const InputDecoration(labelText: 'Word or question')), TextField(controller: meaning, decoration: const InputDecoration(labelText: 'Meaning or answer')), TextField(controller: example, decoration: const InputDecoration(labelText: 'Example (optional)'))])), actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save'))]));
    if (ok == true && word.text.trim().isNotEmpty && meaning.text.trim().isNotEmpty) {
      setState(() { if (card == null) { widget.deck.cards.add(Flashcard(DateTime.now().microsecondsSinceEpoch.toString(), word.text.trim(), meaning.text.trim(), example: example.text.trim())); } else { card.word = word.text.trim(); card.meaning = meaning.text.trim(); card.example = example.text.trim(); } });
      await widget.onChanged();
    }
    word.dispose(); meaning.dispose(); example.dispose();
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.deck.name), actions: [PopupMenuButton<String>(onSelected: (v) async {
      if (v == 'rename') { final c = TextEditingController(text: widget.deck.name); final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(title: const Text('Rename deck'), content: TextField(controller: c), actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save'))])); if (ok == true && c.text.trim().isNotEmpty) { setState(() => widget.deck.name = c.text.trim()); await widget.onChanged(); } c.dispose(); }
    }, itemBuilder: (_) => const [PopupMenuItem(value: 'rename', child: Text('Rename deck'))])]),
    floatingActionButton: FloatingActionButton.extended(onPressed: () => edit(), backgroundColor: green, foregroundColor: Colors.white, icon: const Icon(Icons.add), label: const Text('Add card')),
    body: ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 100), children: [
      Text(widget.deck.description, style: const TextStyle(color: Colors.grey)), const SizedBox(height: 16), Text(widget.deck.cards.length.toString() + ' cards · tap a card to edit', style: const TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 10), ...widget.deck.cards.map((c) => Card(margin: const EdgeInsets.only(bottom: 9), child: ListTile(onTap: () => edit(c), title: Text(c.word, style: const TextStyle(fontWeight: FontWeight.w900)), subtitle: Text(c.meaning, maxLines: 2, overflow: TextOverflow.ellipsis), trailing: PopupMenuButton<String>(onSelected: (v) async { if (v == 'edit') edit(c); if (v == 'delete') { setState(() => widget.deck.cards.remove(c)); await widget.onChanged(); } }, itemBuilder: (_) => const [PopupMenuItem(value: 'edit', child: Text('Edit')), PopupMenuItem(value: 'delete', child: Text('Delete'))]))))
    ])
  );
}

class ReviewPage extends StatefulWidget {
  const ReviewPage({super.key, required this.cards, required this.onRate});
  final List<Flashcard> cards; final Future<void> Function(Flashcard, int) onRate;
  @override State<ReviewPage> createState() => _ReviewPageState();
}
class _ReviewPageState extends State<ReviewPage> {
  int index = 0; bool revealed = false, saving = false;
  @override Widget build(BuildContext context) {
    final done = index >= widget.cards.length;
    return Scaffold(appBar: AppBar(title: const Text('Review session')), body: Padding(padding: const EdgeInsets.all(20), child: done
      ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.celebration_rounded, color: green, size: 60), const SizedBox(height: 14), const Text('Session complete!', style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900)), const SizedBox(height: 8), Text('You reviewed ' + index.toString() + ' cards.'), const SizedBox(height: 20), FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))]))
      : Column(children: [
        Row(children: [Text('CARD ' + (index + 1).toString() + ' OF ' + widget.cards.length.toString(), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1.2, color: green)), const Spacer(), Text(((index / widget.cards.length) * 100).round().toString() + '%')]),
        const SizedBox(height: 10), LinearProgressIndicator(value: index / widget.cards.length, color: green, backgroundColor: pale), const Spacer(),
        Container(width: double.infinity, constraints: const BoxConstraints(minHeight: 280), padding: const EdgeInsets.all(25), decoration: BoxDecoration(color: Theme.of(context).cardColor, borderRadius: BorderRadius.circular(26), border: Border.all(color: green.withValues(alpha: 0.18))), child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(revealed ? 'MEANING' : 'WORD / QUESTION', style: const TextStyle(color: green, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.5)), const SizedBox(height: 24),
          Text(revealed ? widget.cards[index].meaning : widget.cards[index].word, textAlign: TextAlign.center, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, height: 1.2)),
          if (revealed && widget.cards[index].example.isNotEmpty) ...[const SizedBox(height: 18), Text(widget.cards[index].example, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey, fontStyle: FontStyle.italic))],
          const SizedBox(height: 24), if (!revealed) OutlinedButton.icon(onPressed: () => setState(() => revealed = true), icon: const Icon(Icons.visibility_outlined), label: const Text('Reveal answer'))
        ])),
        const Spacer(), if (revealed) ...[const Text('How well did you remember?', style: TextStyle(fontWeight: FontWeight.w800)), const SizedBox(height: 12), Row(children: [rate('Again', 1, const Color(0xFFB94C4C)), rate('Hard', 3, const Color(0xFFB47A36)), rate('Good', 4, green), rate('Easy', 5, const Color(0xFF3979A8))])], const SizedBox(height: 10)
      ])
    ));
  }
  Widget rate(String label, int score, Color color) => Expanded(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: FilledButton(
        onPressed: saving ? null : () async {
          setState(() => saving = true);
          try {
            await widget.onRate(widget.cards[index], score);
            if (mounted) setState(() { index++; revealed = false; saving = false; });
          } catch (_) {
            if (mounted) {
              setState(() => saving = false);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Could not save this review. Your card was not skipped; please try again.')),
              );
            }
          }
        },
        style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 13)),
        child: Text(label, style: const TextStyle(fontSize: 11)),
      ),
    ),
  );
}
