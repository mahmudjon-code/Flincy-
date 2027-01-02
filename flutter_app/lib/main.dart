import 'package:flutter/material.dart';
import 'data/flincy_store.dart';

const green = Color(0xFF287653);
const pale = Color(0xFFE4F1E8);
const canvas = Color(0xFFF7F8F5);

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
  @override void initState() { super.initState(); _restoreTheme(); }
  Future<void> _restoreTheme() async {
    try {
      await FlincyStore.instance.initialize().timeout(const Duration(seconds: 12));
      final saved = await FlincyStore.instance.loadDarkMode().timeout(const Duration(seconds: 5));
      if (mounted && saved != null) setState(() => dark = saved);
    } catch (_) {}
  }
  void _toggleTheme() {
    final next = !dark;
    setState(() => dark = next);
    FlincyStore.instance.saveDarkMode(next).catchError((_) {});
  }
  @override Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false, title: 'Flincy', themeMode: dark ? ThemeMode.dark : ThemeMode.light,
    theme: ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: green), scaffoldBackgroundColor: canvas,
      appBarTheme: const AppBarTheme(backgroundColor: canvas, foregroundColor: Color(0xFF17251E), elevation: 0),
      cardTheme: CardThemeData(color: Colors.white, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)))),
    darkTheme: ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: green, brightness: Brightness.dark),
      cardTheme: CardThemeData(elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)))),
    home: LibraryScreen(dark: dark, onTheme: _toggleTheme));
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
  String search = '';
  @override void initState() { super.initState(); load(); }
  Future<void> load() async {
    if (mounted) setState(() { loading = true; loadError = null; });
    try {
      final store = FlincyStore.instance;
      await store.initialize().timeout(const Duration(seconds: 12));
      final saved = await store.loadDecks().timeout(const Duration(seconds: 8));
      final loaded = saved.map(Deck.fromJson).toList();
      if (mounted) setState(() { decks = loaded; loading = false; });
    } catch (e) {
      if (mounted) setState(() { loading = false; loadError = e.toString(); });
    }
  }
  Future<void> save() async => FlincyStore.instance.saveDecks(decks.map((d) => d.toJson()).toList());

  Future<void> createDeck() async {
    final name = TextEditingController(), description = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: const Text('Create a study set'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'Set title')),
        TextField(controller: description, decoration: const InputDecoration(labelText: 'Description (optional)'))]),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Create'))]));
    if (ok == true && name.text.trim().isNotEmpty) {
      final deck = Deck(DateTime.now().microsecondsSinceEpoch.toString(), name.text.trim(), description.text.trim());
      setState(() => decks.insert(0, deck));
      try { await save(); } catch (_) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not save the set. Try again.'))); }
    }
    name.dispose(); description.dispose();
  }
  Future<void> openDeck(Deck deck) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => DeckPage(deck: deck,
      onChanged: () async { await save(); if (mounted) setState(() {}); },
      onDelete: () async { setState(() => decks.remove(deck)); await save(); })));
    if (mounted) setState(() {});
  }

  @override Widget build(BuildContext context) {
    if (loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (loadError != null) return Scaffold(body: Center(child: Padding(padding: const EdgeInsets.all(24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.storage_outlined, size: 42, color: green), const SizedBox(height: 14),
        const Text('Could not load your sets', textAlign: TextAlign.center, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8), Text(loadError!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey)),
        const SizedBox(height: 18), FilledButton.icon(onPressed: load, icon: const Icon(Icons.refresh), label: const Text('Try again'))]))));
    final visible = decks.where((d) => d.name.toLowerCase().contains(search.toLowerCase()) || d.description.toLowerCase().contains(search.toLowerCase())).toList();
    return Scaffold(
      appBar: AppBar(title: Row(children: [
        Container(width: 34, height: 34, decoration: BoxDecoration(color: green, borderRadius: BorderRadius.circular(10)),
          child: const Icon(Icons.style_rounded, color: Colors.white, size: 19)),
        const SizedBox(width: 10), const Text('flincy', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: -.6))]),
        actions: [IconButton(onPressed: widget.onTheme, icon: Icon(widget.dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined)), const SizedBox(width: 4)]),
      floatingActionButton: FloatingActionButton.extended(onPressed: createDeck, backgroundColor: green, foregroundColor: Colors.white,
        icon: const Icon(Icons.add), label: const Text('Create set')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 100), children: [
        const Text('YOUR LIBRARY', style: TextStyle(color: green, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.4)),
        const SizedBox(height: 7), const Text('Study anything.', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: -.8)),
        const SizedBox(height: 5), Text('Create sets and learn with flashcards.', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        const SizedBox(height: 20),
        TextField(onChanged: (v) => setState(() => search = v), decoration: InputDecoration(hintText: 'Search your sets',
          prefixIcon: const Icon(Icons.search), filled: true, fillColor: Theme.of(context).cardColor,
          contentPadding: const EdgeInsets.symmetric(vertical: 14), border: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: BorderSide.none))),
        const SizedBox(height: 22),
        Row(children: [const Text('Your study sets', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)), const Spacer(), Text('\${visible.length}', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))]),
        const SizedBox(height: 12),
        if (visible.isEmpty) Padding(padding: const EdgeInsets.only(top: 35), child: Column(children: [
          Icon(Icons.collections_bookmark_outlined, size: 48, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 12), Text(search.isEmpty ? 'Your library is empty' : 'No sets found', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          const SizedBox(height: 5), Text(search.isEmpty ? 'Create your first set to get started.' : 'Try another search.',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))]))
        else ...visible.map((d) => Padding(padding: const EdgeInsets.only(bottom: 11),
          child: Material(color: Theme.of(context).cardColor, borderRadius: BorderRadius.circular(18),
            child: InkWell(borderRadius: BorderRadius.circular(18), onTap: () => openDeck(d), child: Padding(padding: const EdgeInsets.all(16),
              child: Row(children: [
                Container(width: 48, height: 48, decoration: BoxDecoration(color: pale, borderRadius: BorderRadius.circular(14)),
                  child: const Icon(Icons.style_rounded, color: green)),
                const SizedBox(width: 13), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(d.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)), const SizedBox(height: 4),
                  Text(d.description.isEmpty ? 'Flashcard set' : d.description, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 5), Text('\${d.cards.length} terms', style: const TextStyle(color: green, fontSize: 12, fontWeight: FontWeight.w700))])),
                Icon(Icons.chevron_right, color: Theme.of(context).colorScheme.outline)])))))),
      ]));
  }
}

class DeckPage extends StatefulWidget {
  const DeckPage({super.key, required this.deck, required this.onChanged, required this.onDelete});
  final Deck deck; final Future<void> Function() onChanged; final Future<void> Function() onDelete;
  @override State<DeckPage> createState() => _DeckPageState();
}
class _DeckPageState extends State<DeckPage> {
  Future<void> edit([Flashcard? card]) async {
    final term = TextEditingController(text: card?.word ?? '');
    final definition = TextEditingController(text: card?.meaning ?? '');
    final example = TextEditingController(text: card?.example ?? '');
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: Text(card == null ? 'Add flashcard' : 'Edit flashcard'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: term, autofocus: true, decoration: const InputDecoration(labelText: 'Term')),
        TextField(controller: definition, decoration: const InputDecoration(labelText: 'Definition')),
        TextField(controller: example, decoration: const InputDecoration(labelText: 'Example (optional)'))])),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save'))]));
    if (ok == true && term.text.trim().isNotEmpty && definition.text.trim().isNotEmpty) {
      setState(() {
        if (card == null) widget.deck.cards.add(Flashcard(DateTime.now().microsecondsSinceEpoch.toString(),
          term.text.trim(), definition.text.trim(), example: example.text.trim()));
        else { card.word = term.text.trim(); card.meaning = definition.text.trim(); card.example = example.text.trim(); }
      });
      try { await widget.onChanged(); } catch (_) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not save changes. Try again.'))); }
    }
    term.dispose(); definition.dispose(); example.dispose();
  }

  Future<void> renameDeck() async {
    final c = TextEditingController(text: widget.deck.name);
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(title: const Text('Rename set'),
      content: TextField(controller: c, autofocus: true), actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save'))]));
    if (ok == true && c.text.trim().isNotEmpty) { setState(() => widget.deck.name = c.text.trim()); await widget.onChanged(); }
    c.dispose();
  }

  Future<void> deleteDeck() async {
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: const Text('Delete this set?'),
      content: const Text('The set and all its flashcards will be deleted from this device.'),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete'))]));
    if (ok == true) { await widget.onDelete(); if (mounted) Navigator.pop(context); }
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.deck.name, style: const TextStyle(fontWeight: FontWeight.w800)),
      actions: [PopupMenuButton<String>(onSelected: (v) { if (v == 'rename') renameDeck(); if (v == 'delete') deleteDeck(); },
        itemBuilder: (_) => const [PopupMenuItem(value: 'rename', child: Text('Rename set')), PopupMenuItem(value: 'delete', child: Text('Delete set'))])]),
    floatingActionButton: FloatingActionButton.extended(onPressed: () => edit(), backgroundColor: green, foregroundColor: Colors.white,
      icon: const Icon(Icons.add), label: const Text('Add flashcard')),
    body: ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 100), children: [
      if (widget.deck.description.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 14),
        child: Text(widget.deck.description, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))),
      Row(children: [Text('\${widget.deck.cards.length} flashcards', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const Spacer(), if (widget.deck.cards.isNotEmpty) TextButton.icon(
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => StudyPage(deck: widget.deck))),
          icon: const Icon(Icons.play_arrow_rounded), label: const Text('Study'))]),
      const SizedBox(height: 8),
      if (widget.deck.cards.isEmpty) Padding(padding: const EdgeInsets.only(top: 38), child: Column(children: [
        Icon(Icons.style_outlined, size: 48, color: Theme.of(context).colorScheme.outline), const SizedBox(height: 12),
        const Text('No flashcards yet', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(height: 5), Text('Add a term and its definition.', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))]))
      else ...widget.deck.cards.asMap().entries.map((entry) {
        final card = entry.value;
        return Padding(padding: const EdgeInsets.only(bottom: 11), child: Material(color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(16), child: InkWell(borderRadius: BorderRadius.circular(16), onTap: () => edit(card),
            child: Padding(padding: const EdgeInsets.all(16), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('\${entry.key + 1}'.padLeft(2, '0'), style: const TextStyle(color: green, fontWeight: FontWeight.w800, fontSize: 12)),
              const SizedBox(width: 14), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(card.word, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)), const SizedBox(height: 7),
                Text(card.meaning, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.35)),
                if (card.example.isNotEmpty) ...[const SizedBox(height: 7), Text(card.example,
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12, fontStyle: FontStyle.italic))]])),
              Icon(Icons.edit_outlined, size: 18, color: Theme.of(context).colorScheme.outline)])))));}),
    ]));
}

class StudyPage extends StatefulWidget {
  const StudyPage({super.key, required this.deck});
  final Deck deck;
  @override State<StudyPage> createState() => _StudyPageState();
}
class _StudyPageState extends State<StudyPage> {
  int index = 0;
  bool flipped = false;
  void next() {
    if (index < widget.deck.cards.length - 1) setState(() { index++; flipped = false; });
    else Navigator.pop(context);
  }
  void previous() { if (index > 0) setState(() { index--; flipped = false; }); }

  @override Widget build(BuildContext context) {
    final cards = widget.deck.cards;
    if (cards.isEmpty) return const Scaffold(body: Center(child: Text('No flashcards in this set.')));
    final card = cards[index];
    return Scaffold(appBar: AppBar(title: const Text('Flashcards')),
      body: Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 24), child: Column(children: [
        Row(children: [Text('\${index + 1} / \${cards.length}', style: const TextStyle(fontWeight: FontWeight.w800)),
          const Spacer(), Text('\${((index + 1) / cards.length * 100).round()}%',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))]),
        const SizedBox(height: 9), ClipRRect(borderRadius: BorderRadius.circular(20),
          child: LinearProgressIndicator(value: (index + 1) / cards.length, minHeight: 5, color: green)),
        const Spacer(),
        GestureDetector(onTap: () => setState(() => flipped = !flipped), child: Container(width: double.infinity,
          constraints: const BoxConstraints(minHeight: 330), padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(color: Theme.of(context).cardColor, borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: .5)),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .045), blurRadius: 20, offset: const Offset(0, 8))]),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(flipped ? 'DEFINITION' : 'TERM', style: const TextStyle(color: green, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
            const SizedBox(height: 28),
            Text(flipped ? card.meaning : card.word, textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 29, height: 1.25, fontWeight: FontWeight.w800, letterSpacing: -.5)),
            if (flipped && card.example.isNotEmpty) ...[const SizedBox(height: 20), Text(card.example, textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontStyle: FontStyle.italic, height: 1.4))],
            const SizedBox(height: 32), Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.touch_app_outlined, size: 17, color: Theme.of(context).colorScheme.onSurfaceVariant),
              const SizedBox(width: 7), Text(flipped ? 'Tap to see term' : 'Tap to flip card',
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12))]),
          ]))),
        const Spacer(),
        Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: index == 0 ? null : previous,
            icon: const Icon(Icons.arrow_back_rounded), label: const Text('Previous'),
            style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 15)))),
          const SizedBox(width: 12),
          Expanded(child: FilledButton.icon(onPressed: next,
            icon: Icon(index == cards.length - 1 ? Icons.check_rounded : Icons.arrow_forward_rounded),
            label: Text(index == cards.length - 1 ? 'Finish' : 'Next'),
            style: FilledButton.styleFrom(backgroundColor: green, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 15)))),
        ]),
      ])));
  }
}
