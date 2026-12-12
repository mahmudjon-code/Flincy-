import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:vibration/vibration.dart';

import 'word_models.dart';

const levels = <String>[
  'A1','A2','B1','B2','C1','C2','A1–A2','A2–B1','B1–B2','B2–C1','C1–C2','IELTS фразы'
];
const palette = <String, Color>{
  'blue': Color(0xFF4255FF), 'gold': Color(0xFFE3B341), 'green': Color(0xFF18AE79),
  'red': Color(0xFFE5484D), 'violet': Color(0xFF8B5CF6), 'teal': Color(0xFF14B8A6),
  'pink': Color(0xFFEC4899), 'orange': Color(0xFFF97316), 'sky': Color(0xFF38BDF8),
  'lime': Color(0xFF84CC16), 'graphite': Color(0xFF94A3B8),
};
const intervalDays = [1, 2, 4, 8, 16, 32, 64];
String uid() => '${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(999999)}';
String dayKey([DateTime? date]) => (date ?? DateTime.now()).toIso8601String().substring(0, 10);
bool isDue(WordCard c) => c.due == 0 || c.due <= DateTime.now().millisecondsSinceEpoch;
String pluralCards(int n) {
  final a = n % 10, b = n % 100;
  if (a == 1 && b != 11) return 'карточка';
  if (a >= 2 && a <= 4 && (b < 10 || b >= 20)) return 'карточки';
  return 'карточек';
}

final app = AppController();
final tts = FlutterTts();
final notifications = FlutterLocalNotificationsPlugin();

class AppController extends ChangeNotifier {
  WordStore store = WordStore();
  bool ready = false;
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('wordcards.v1') ?? prefs.getString('flincy_decks');
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic> && decoded['decks'] is List) {
          store = WordStore.fromJson(decoded);
        }
      } catch (_) {}
    }
    // Migrate the earlier native prototype format if it exists.
    if (store.decks.isEmpty) {
      final old = prefs.getString('flincy_decks');
      if (old != null) {
        try {
          final list = jsonDecode(old) as List;
          store.decks = list.map((e) {
            final m = Map<String, dynamic>.from(e);
            return WordDeck(id: (m['id'] ?? uid()).toString(), name: (m['name'] ?? 'Колода').toString(),
              cards: (m['cards'] as List? ?? []).map((c) {
                final x = Map<String, dynamic>.from(c);
                return WordCard(id: (x['id'] ?? uid()).toString(), en: (x['word'] ?? '').toString(), tr: (x['meaning'] ?? '').toString(), ex: (x['example'] ?? '').toString(), ok: (x['reviews'] ?? 0) as int);
              }).toList());
          }).toList();
        } catch (_) {}
      }
    }
    ready = true;
    notifyListeners();
  }
  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('wordcards.v1', store.encode());
    notifyListeners();
  }
  WordCard? card(String id) {
    for (final d in store.decks) {
      for (final c in d.cards) { if (c.id == id) return c; }
    }
    return null;
  }
  WordDeck? deck(String id) {
    for (final d in store.decks) { if (d.id == id) return d; }
    return null;
  }
  List<WordCard> get allCards => store.decks.expand((d) => d.cards).toList();
  int get total => allCards.length;
  int get dueCount => allCards.where((c) => c.due > 0 && isDue(c)).length;
  int get hardCount => allCards.where((c) => c.hard).length;
  Map<String, dynamic> logFor([String? key]) {
    final x = store.log[key ?? dayKey()];
    if (x is Map) return {'k': (x['k'] as num?)?.toInt() ?? 0, 'd': (x['d'] as num?)?.toInt() ?? 0};
    return {'k': 0, 'd': 0};
  }
  int get streak {
    final goal = (store.settings['goal'] as num?)?.toInt() ?? 20;
    var date = DateTime.now();
    var count = 0;
    while (true) {
      final l = logFor(dayKey(date));
      if ((l['k'] as int) + (l['d'] as int) >= goal) { count++; date = date.subtract(const Duration(days: 1)); }
      else if (count == 0 && dayKey(date) == dayKey()) { date = date.subtract(const Duration(days: 1)); }
      else { break; }
    }
    return count;
  }
  Future<void> grade(WordCard c, bool known, {bool clearHard = false}) async {
    c.seen++;
    if (known) {
      c.st = 1; c.ok++; c.box = min(c.box + 1, 7);
      c.due = DateTime.now().add(Duration(days: intervalDays[c.box - 1])).millisecondsSinceEpoch;
      if (clearHard) c.hard = false;
    } else {
      c.st = 2; c.bad++; c.hard = true; c.box = 0;
      c.due = DateTime.now().add(const Duration(minutes: 10)).millisecondsSinceEpoch;
    }
    final l = logFor();
    l[known ? 'k' : 'd'] = (l[known ? 'k' : 'd'] as int) + 1;
    store.log[dayKey()] = l;
    await save();
  }
  Future<void> undoGrade(WordCard c, Map<String, dynamic> old, bool known, String date) async {
    final restored = WordCard.fromJson(old);
    c.en=restored.en; c.tr=restored.tr; c.ex=restored.ex; c.note=restored.note; c.img=restored.img;
    c.st=restored.st; c.hard=restored.hard; c.due=restored.due; c.box=restored.box;
    c.ok=restored.ok; c.bad=restored.bad; c.seen=restored.seen; c.lvl=restored.lvl;
    final l = logFor(date); l[known ? 'k' : 'd'] = max(0, (l[known ? 'k' : 'd'] as int) - 1);
    store.log[date] = l;
    await save();
  }
}

Future<void> speak(String text) async {
  try {
    await tts.setLanguage((app.store.settings['vacc'] ?? 'en-US').toString());
    await tts.setSpeechRate(((app.store.settings['vrate'] ?? .9) as num).toDouble());
    await tts.stop();
    await tts.speak(text);
  } catch (_) {}
}

Future<void> initNotifications() async {
  tzdata.initializeTimeZones();
  try { final info = await FlutterTimezone.getLocalTimezone(); tz.setLocalLocation(tz.getLocation(info.identifier)); } catch (_) {}
  const android = AndroidInitializationSettings('@mipmap/ic_launcher');
  const settings = InitializationSettings(android: android);
  await notifications.initialize(settings);
  final androidPlugin = notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  await androidPlugin?.requestNotificationsPermission();
}

Future<void> syncReminder() async {
  final n = app.store.settings['notif'];
  if (n is! Map || n['on'] != true) {
    for (var id = 7001; id <= 7008; id++) { await notifications.cancel(id); }
    return;
  }
  final h = (n['h'] as num?)?.toInt() ?? 20;
  final m = (n['m'] as num?)?.toInt() ?? 0;
  final days = (n['d'] as List? ?? [1,2,3,4,5,6,7]).map((e) => (e as num).toInt()).toSet();
  for (var id = 7001; id <= 7008; id++) { await notifications.cancel(id); }
  for (var weekday = 1; weekday <= 7; weekday++) {
    if (!days.contains(weekday)) continue;
    var next = tz.TZDateTime.now(tz.local);
    next = tz.TZDateTime(tz.local, next.year, next.month, next.day, h, m);
    while (next.weekday != weekday || !next.isAfter(tz.TZDateTime.now(tz.local))) {
      next = next.add(const Duration(days: 1));
    }
    await notifications.zonedSchedule(
      7001 + weekday,
      'Пора повторить слова',
      'Несколько минут практики помогут сохранить серию.',
      next,
      const NotificationDetails(android: AndroidNotificationDetails(
        'word_cards_reminders', 'Напоминания Word Cards',
        channelDescription: 'Ежедневные напоминания о повторении слов',
        importance: Importance.defaultImportance, priority: Priority.defaultPriority)),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
    );
  }
}

Future<bool> askConfirm(BuildContext context, String title, String message) async {
  return (await showDialog<bool>(context: context, builder: (c) => AlertDialog(
    title: Text(title), content: Text(message),
    actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Отмена')),
      FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Подтвердить'))],
  ))) ?? false;
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await app.load();
  await initNotifications();
  await syncReminder();
  runApp(const WordCardsApp());
}

class WordCardsApp extends StatelessWidget {
  const WordCardsApp({super.key});
  @override Widget build(BuildContext context) => AnimatedBuilder(animation: app, builder: (context, _) {
    final s = app.store.settings;
    final seed = palette[s['accent'] ?? 'blue'] ?? palette['blue']!;
    final light = ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.light), scaffoldBackgroundColor: const Color(0xFFF3F4FB), appBarTheme: const AppBarTheme(backgroundColor: Color(0xFFF3F4FB), elevation: 0));
    final dark = ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.dark), scaffoldBackgroundColor: const Color(0xFF0A092D), appBarTheme: const AppBarTheme(backgroundColor: Color(0xFF0A092D), elevation: 0));
    final mode = s['theme'] == 'light' ? ThemeMode.light : s['theme'] == 'auto' ? ThemeMode.system : ThemeMode.dark;
    final scale = s['fs'] == 'sm' ? .92 : s['fs'] == 'lg' ? 1.12 : 1.0;
    return MaterialApp(debugShowCheckedModeBanner: false, title: 'Word Cards', theme: light, darkTheme: dark, themeMode: mode, builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child ?? const SizedBox()), home: const HomeShell());
  });
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int tab = 0;

  void _openStats() {
    Navigator.push(context, MaterialPageRoute(builder: (_) => const StatsPage()));
  }

  void _openSettings() {
    Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsPage()));
  }

  @override
  Widget build(BuildContext context) {
    if (!app.ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      body: IndexedStack(
        index: tab,
        children: [
          LibraryPage(onSettings: _openSettings, onStats: _openStats),
          const LevelsPage(),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          height: 66,
          margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          decoration: BoxDecoration(
            color: _homeSurface(context),
            border: Border.all(color: _homeLine(context)),
            borderRadius: BorderRadius.circular(28),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(
                  Theme.of(context).brightness == Brightness.dark ? .28 : .08,
                ),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            children: [
              Expanded(
                child: _HomeNavButton(
                  selected: tab == 0,
                  icon: Icons.grid_view_rounded,
                  label: 'Колоды',
                  onTap: () => setState(() => tab = 0),
                ),
              ),
              SizedBox(
                width: 62,
                child: Center(
                  child: SizedBox(
                    width: 50,
                    height: 50,
                    child: FloatingActionButton(
                      heroTag: 'home_add_deck',
                      elevation: 4,
                      onPressed: () => createDeck(context),
                      child: const Icon(Icons.add, size: 27),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: _HomeNavButton(
                  selected: tab == 1,
                  icon: Icons.layers_rounded,
                  label: 'Уровни',
                  onTap: () => setState(() => tab = 1),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HomeNavButton extends StatelessWidget {
  const _HomeNavButton({
    required this.selected,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final bool selected;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final active = Theme.of(context).colorScheme.secondary;
    final muted = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFFA6AEC8)
        : const Color(0xFF69708D);
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: SizedBox(
        height: 58,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 23, color: selected ? active : muted),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: selected ? active : muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Color _homeSurface(BuildContext context) {
  if (Theme.of(context).brightness == Brightness.light) {
    return const Color(0xFFFFFFFF);
  }
  const surfaces = <String, Color>{
    'blue': Color(0xFF2E3856),
    'gold': Color(0xFF3A3120),
    'green': Color(0xFF1F3A2E),
    'red': Color(0xFF3D2226),
    'violet': Color(0xFF36285A),
    'teal': Color(0xFF17403C),
    'pink': Color(0xFF402133),
    'orange': Color(0xFF3D2A18),
    'sky': Color(0xFF1C3550),
    'lime': Color(0xFF2E4018),
    'graphite': Color(0xFF2A2F3A),
  };
  return surfaces[app.store.settings['accent']?.toString() ?? 'blue'] ??
      surfaces['blue']!;
}

Color _homeLine(BuildContext context) {
  if (Theme.of(context).brightness == Brightness.light) {
    return const Color(0xFFD4D9EC);
  }
  const lines = <String, Color>{
    'blue': Color(0xFF3A4466),
    'gold': Color(0xFF54472C),
    'green': Color(0xFF2C5240),
    'red': Color(0xFF583238),
    'violet': Color(0xFF4C3B7A),
    'teal': Color(0xFF266158),
    'pink': Color(0xFF5F3350),
    'orange': Color(0xFF5C4128),
    'sky': Color(0xFF2D4E72),
    'lime': Color(0xFF44602A),
    'graphite': Color(0xFF3D4454),
  };
  return lines[app.store.settings['accent']?.toString() ?? 'blue'] ??
      lines['blue']!;
}

int _deckHue(String value) {
  var x = 0;
  for (final rune in value.runes) {
    x = (x * 31 + rune) % 360;
  }
  return x;
}

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key, required this.onSettings, required this.onStats});
  final VoidCallback onSettings;
  final VoidCallback onStats;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: app,
      builder: (context, _) {
        final log = app.logFor();
        final done = (log['k'] as int) + (log['d'] as int);
        final goal = (app.store.settings['goal'] as num?)?.toInt() ?? 20;
        final safeGoal = max(1, goal);
        final progress = (done / safeGoal).clamp(0.0, 1.0).toDouble();
        final accent =
            palette[app.store.settings['accent']?.toString() ?? 'blue'] ??
                palette['blue']!;
        final dark = Theme.of(context).brightness == Brightness.dark;
        final hardCards = app.allCards.where((c) => c.hard).toList();
        final matches = <({WordDeck deck, WordCard card})>[];
        if (query.trim().isNotEmpty) {
          final q = query.trim().toLowerCase();
          for (final d in app.store.decks) {
            for (final c in d.cards) {
              if (c.en.toLowerCase().contains(q) ||
                  c.tr.toLowerCase().contains(q)) {
                matches.add((deck: d, card: c));
              }
            }
          }
        }
        final lastBackup =
            (app.store.settings['lastBackup'] as num?)?.toInt() ?? 0;
        final snooze =
            (app.store.settings['bkSnooze'] as num?)?.toInt() ?? 0;
        final total = app.total;
        final showBackup = total >= 5 &&
            DateTime.now().millisecondsSinceEpoch - lastBackup >=
                7 * 86400000 &&
            DateTime.now().millisecondsSinceEpoch >= snooze;

        return SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: CustomScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
                    sliver: SliverToBoxAdapter(
                      child: Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Библиотека',
                              style: TextStyle(
                                fontSize: 28,
                                height: 1.15,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Статистика',
                            onPressed: widget.onStats,
                            icon: const Icon(Icons.insights_rounded, size: 25),
                          ),
                          const SizedBox(width: 2),
                          IconButton(
                            tooltip: 'Настройки',
                            onPressed: widget.onSettings,
                            icon: const Icon(Icons.settings_rounded, size: 24),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    sliver: SliverToBoxAdapter(
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 18),
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [accent, const Color(0xFF1B1450)],
                          ),
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Сегодня',
                                    style: TextStyle(
                                      color: Color(0xFFE4E6F5),
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '$done / $goal',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 40,
                                      height: 1.1,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  const SizedBox(height: 1),
                                  const Text(
                                    'карточек пройдено',
                                    style: TextStyle(
                                      color: Color(0xFFE4E6F5),
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(5),
                                    child: LinearProgressIndicator(
                                      value: progress,
                                      minHeight: 4,
                                      backgroundColor: Colors.white24,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 7,
                                    children: [
                                      _HomeHeroChip(
                                        label: 'К повторению: ' + app.dueCount.toString(),
                                      ),
                                      _HomeHeroChip(
                                        label: 'Серия: ' + app.streak.toString(),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: const Color(0xFF14142E),
                                disabledBackgroundColor:
                                    Colors.white.withOpacity(.5),
                                disabledForegroundColor:
                                    const Color(0xFF14142E).withOpacity(.5),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 13,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                textStyle: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                              onPressed: app.store.decks.isEmpty
                                  ? null
                                  : () => launchStudy(
                                        context,
                                        app.allCards
                                            .where((c) => c.due == 0 || isDue(c))
                                            .toList(),
                                        mode: 'due',
                                      ),
                              child: const Text('Продолжить'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (showBackup)
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                      sliver: SliverToBoxAdapter(
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: _homeSurface(context),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: _homeLine(context)),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Сделайте резервную копию',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      lastBackup > 0
                                          ? 'Последняя была больше недели назад'
                                          : 'Копий ещё не было',
                                      style: TextStyle(
                                        color: dark
                                            ? const Color(0xFFA6AEC8)
                                            : const Color(0xFF5B6283),
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              TextButton(
                                onPressed: () async {
                                  app.store.settings['bkSnooze'] =
                                      DateTime.now()
                                          .add(const Duration(days: 3))
                                          .millisecondsSinceEpoch;
                                  await app.save();
                                },
                                child: const Text('Позже'),
                              ),
                              TextButton(
                                onPressed: widget.onSettings,
                                child: const Text('Открыть'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                    sliver: SliverToBoxAdapter(
                      child: TextField(
                        onChanged: (value) => setState(() => query = value),
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          hintText: 'Поиск по слову или переводу',
                          prefixIcon: const Icon(Icons.search_rounded),
                          filled: true,
                          fillColor: _homeSurface(context),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 13,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: _homeLine(context)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: _homeLine(context)),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(
                              color: accent,
                              width: 1.6,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (query.trim().isNotEmpty)
                    if (matches.isEmpty)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 32,
                          ),
                          child: Text(
                            'Ничего не найдено',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Color(0xFFA6AEC8)),
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
                        sliver: SliverList(
                          delegate: SliverChildBuilderDelegate(
                            (context, index) {
                              final item = matches[index];
                              return Container(
                                margin: const EdgeInsets.only(bottom: 10),
                                decoration: BoxDecoration(
                                  color: _homeSurface(context),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: _homeLine(context)),
                                ),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(16),
                                  onTap: () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          DeckPage(deck: item.deck),
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 13,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.card.en,
                                          style: const TextStyle(
                                            fontSize: 17,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(item.card.tr),
                                        const SizedBox(height: 3),
                                        Text(
                                          item.deck.name,
                                          style: TextStyle(
                                            color: dark
                                                ? const Color(0xFFA6AEC8)
                                                : const Color(0xFF5B6283),
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                            childCount: matches.length,
                          ),
                        ),
                      ),
                  if (query.trim().isEmpty)
                    if (app.store.decks.isEmpty)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(18, 38, 18, 24),
                          child: Text(
                            'Колод пока нет.\nСоздайте первую, чтобы добавить слова.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Color(0xFFA6AEC8),
                              height: 1.6,
                            ),
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                        sliver: SliverGrid(
                          delegate: SliverChildBuilderDelegate(
                            (context, index) => _HomeDeckTile(
                              deck: app.store.decks[index],
                            ),
                            childCount: app.store.decks.length,
                          ),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 12,
                            mainAxisExtent: 164,
                          ),
                        ),
                      ),
                  if (query.trim().isEmpty && hardCards.isNotEmpty)
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(18, 2, 18, 28),
                      sliver: SliverToBoxAdapter(
                        child: OutlinedButton(
                          onPressed: () => launchStudy(
                            context,
                            hardCards,
                            mode: 'hard',
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor:
                                Theme.of(context).colorScheme.onSurface,
                            side: BorderSide(color: _homeLine(context)),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: Text('Трудные слова (' + hardCards.length.toString() + ')'),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _HomeHeroChip extends StatelessWidget {
  const _HomeHeroChip({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(.16),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
}

class _HomeDeckTile extends StatelessWidget {
  const _HomeDeckTile({required this.deck});
  final WordDeck deck;

  @override
  Widget build(BuildContext context) {
    final hue = _deckHue(deck.name).toDouble();
    final light = Theme.of(context).brightness == Brightness.light;
    final gradientStart = HSLColor.fromAHSL(
      1,
      hue,
      light ? .70 : .45,
      light ? .86 : .24,
    ).toColor();
    final iconColor = HSLColor.fromAHSL(1, hue, .70, .62).toColor();
    final surface = light ? Colors.white : _homeSurface(context);
    final border = _homeLine(context);
    final learned = deck.cards.where((c) => c.st == 1).length;
    final percent = deck.cards.isEmpty ? 0.0 : learned / deck.cards.length;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => DeckPage(deck: deck)),
        ),
        child: Ink(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [gradientStart, surface],
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: border.withOpacity(light ? .7 : .35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: iconColor,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.auto_stories_rounded,
                  color: Color(0xFF10102A),
                  size: 22,
                ),
              ),
              const Spacer(),
              Text(
                deck.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 17,
                  height: 1.2,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                deck.cards.length.toString() + ' ' + pluralCards(deck.cards.length),
                style: TextStyle(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? const Color(0xFFA6AEC8)
                      : const Color(0xFF5B6283),
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: LinearProgressIndicator(
                  value: percent.clamp(0.0, 1.0).toDouble(),
                  minHeight: 4,
                  backgroundColor: light
                      ? const Color(0xFFE8EBF7)
                      : const Color(0xFF212243),
                  color: const Color(0xFF18AE79),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DeckPage extends StatefulWidget{const DeckPage({super.key,required this.deck});final WordDeck deck;@override State<DeckPage> createState()=>_DeckPageState();}
class _DeckPageState extends State<DeckPage>{String filter='all',level='',query='';String sort='orig';bool selecting=false;final selected=<String>{};
 List<WordCard> get visible{var a=widget.deck.cards.where((c){if(query.isNotEmpty&&!c.en.toLowerCase().contains(query.toLowerCase())&&!c.tr.toLowerCase().contains(query.toLowerCase()))return false;if(level.isNotEmpty&&c.lvl!=level)return false;switch(filter){case'hard':return c.hard;case'new':return c.st==0;case'learn':return c.st==2;case'done':return c.st==1;}return true;}).toList();if(sort=='az')a.sort((x,y)=>x.en.toLowerCase().compareTo(y.en.toLowerCase()));if(sort=='hard')a.sort((x,y)=>(y.hard?1:0).compareTo(x.hard?1:0));return a;}
 Future<void> editCard([WordCard? card])async{final en=TextEditingController(text:card?.en??''),tr=TextEditingController(text:card?.tr??''),ex=TextEditingController(text:card?.ex??''),note=TextEditingController(text:card?.note??'');String? image=card?.img,lv=card?.lvl;final ok=await showModalBottomSheet<bool>(context:context,isScrollControlled:true,builder:(c)=>StatefulBuilder(builder:(c,set)=>Padding(padding:EdgeInsets.fromLTRB(18,18,18,MediaQuery.of(c).viewInsets.bottom+18),child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[Text(card==null?'Новая карточка':'Редактировать карточку',style:const TextStyle(fontSize:21,fontWeight:FontWeight.w900)),TextField(controller:en,decoration:const InputDecoration(labelText:'Слово или фраза')),TextField(controller:tr,decoration:const InputDecoration(labelText:'Перевод')),TextField(controller:ex,maxLines:2,decoration:const InputDecoration(labelText:'Пример')),TextField(controller:note,maxLines:2,decoration:const InputDecoration(labelText:'Заметка')),DropdownButtonFormField<String?>(value:lv,decoration:const InputDecoration(labelText:'Уровень CEFR'),items:[const DropdownMenuItem<String?>(value:null,child:Text('Без уровня')),...levels.map((x)=>DropdownMenuItem<String?>(value:x,child:Text(x)))],onChanged:(v)=>set(()=>lv=v)),Row(children:[TextButton.icon(onPressed:()async{final f=await ImagePicker().pickImage(source:ImageSource.gallery,imageQuality:80,maxWidth:1000);if(f!=null){final bytes=await f.readAsBytes();set(()=>image=base64Encode(bytes));}},icon:const Icon(Icons.image),label:const Text('Фото')),if(image!=null)TextButton(onPressed:()=>set(()=>image=null),child:const Text('Удалить фото'))]),if(image!=null)ClipRRect(borderRadius:BorderRadius.circular(12),child:Image.memory(base64Decode(image!.split(',').last),height:110,errorBuilder:(_,__,___)=>const SizedBox())),const SizedBox(height:10),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Сохранить'))])))));
 if(ok==true&&en.text.trim().isNotEmpty&&tr.text.trim().isNotEmpty){if(card==null)widget.deck.cards.add(WordCard(id:uid(),en:en.text.trim(),tr:tr.text.trim(),ex:ex.text.trim(),note:note.text.trim(),img:image,lvl:lv));else{card.en=en.text.trim();card.tr=tr.text.trim();card.ex=ex.text.trim();card.note=note.text.trim();card.img=image;card.lvl=lv;}await app.save();}
 en.dispose();tr.dispose();ex.dispose();note.dispose();if(mounted)setState((){});
 }
 Future<void> importWords()async{final ctl=TextEditingController();final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Импорт слов'),content:TextField(controller:ctl,maxLines:9,decoration:const InputDecoration(hintText:'apple — яблоко\nreliable — надёжный — A2')),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Импортировать'))]));if(ok==true){final have=widget.deck.cards.map((c)=>c.en.toLowerCase()).toSet();var added=0;for(final line in ctl.text.split(RegExp(r'\r?\n'))){final p=line.split(RegExp(r'\s+[—–-]\s+|\t|;')).map((x)=>x.trim()).toList();if(p.length<2||p[0].isEmpty||p[1].isEmpty||have.contains(p[0].toLowerCase()))continue;final lv=p.length>2&&levels.contains(p.last)?p.removeLast():null;widget.deck.cards.add(WordCard(id:uid(),en:p[0],tr:p[1],ex:p.length>2?p[2]:'',lvl:lv));have.add(p[0].toLowerCase());added++;}await app.save();if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Добавлено: $added')));}ctl.dispose();if(mounted)setState((){});}
 Future<void> bulkAction(String action)async{final ids=selected.toSet();if(action=='delete'){if(await askConfirm(context,'Удалить слова?','Будет удалено: ${ids.length}.'))widget.deck.cards.removeWhere((c)=>ids.contains(c.id));}else if(action=='level'){final l=await selectLevel(context);if(l!=null)for(final c in widget.deck.cards.where((c)=>ids.contains(c.id)))c.lvl=l;}else if(action=='move'){final target=await showModalBottomSheet<WordDeck>(context:context,builder:(c)=>ListView(children:app.store.decks.where((d)=>d.id!=widget.deck.id).map((d)=>ListTile(title:Text(d.name),onTap:()=>Navigator.pop(c,d))).toList()));if(target!=null){target.cards.addAll(widget.deck.cards.where((c)=>ids.contains(c.id)));widget.deck.cards.removeWhere((c)=>ids.contains(c.id));}}selected.clear();await app.save();if(mounted)setState((){});}
 @override Widget build(BuildContext context)=>AnimatedBuilder(animation:app,builder:(context,_)=>Scaffold(appBar:AppBar(title:Text(widget.deck.name),actions:[PopupMenuButton<String>(onSelected:(v)async{if(v=='rename'){final t=TextEditingController(text:widget.deck.name);final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Переименовать'),content:TextField(controller:t),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Сохранить'))]));if(ok==true&&t.text.trim().isNotEmpty){widget.deck.name=t.text.trim();await app.save();setState((){});}t.dispose();}else if(v=='edit'){await Navigator.push(context,MaterialPageRoute(builder:(_)=>DeckEditorPage(deck:widget.deck)));setState((){});}else if(v=='import'){await importWords();}else if(v=='delete'&&await askConfirm(context,'Удалить колоду?','Будут удалены все ${widget.deck.cards.length} карточек.')){app.store.decks.remove(widget.deck);await app.save();if(context.mounted)Navigator.pop(context);}},itemBuilder:(_)=>const [PopupMenuItem(value:'rename',child:Text('Переименовать')),PopupMenuItem(value:'edit',child:Text('Полный редактор колоды')),PopupMenuItem(value:'import',child:Text('Импорт слов')),PopupMenuItem(value:'delete',child:Text('Удалить колоду'))])]),floatingActionButton:FloatingActionButton.extended(onPressed:()=>editCard(),icon:const Icon(Icons.add),label:const Text('Добавить')),body:ListView(padding:const EdgeInsets.all(16),children:[
  Text('${widget.deck.cards.length} ${pluralCards(widget.deck.cards.length)} · выучено ${widget.deck.cards.isEmpty?0:(widget.deck.cards.where((c)=>c.st==1).length/widget.deck.cards.length*100).round()}%'),const SizedBox(height:8),
  Wrap(spacing:7,runSpacing:7,children:[FilledButton(onPressed:()=>launchStudy(context,widget.deck.cards,deck:widget.deck),child:const Text('Учить карточки')),OutlinedButton(onPressed:()=>launchStudy(context,widget.deck.cards.where(isDue).toList(),deck:widget.deck,mode:'due'),child:Text('Повторение (${widget.deck.cards.where(isDue).length})')),OutlinedButton(onPressed:()=>launchStudy(context,widget.deck.cards,deck:widget.deck,mode:'test'),child:const Text('Тест')),OutlinedButton(onPressed:()=>launchStudy(context,widget.deck.cards,deck:widget.deck,mode:'write'),child:const Text('Напиши слово')),OutlinedButton(onPressed:()=>launchStudy(context,widget.deck.cards.where((c)=>c.hard).toList(),deck:widget.deck,mode:'hard'),child:Text('Трудные (${widget.deck.cards.where((c)=>c.hard).length})')),OutlinedButton(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>MatchPage(deck:widget.deck))),child:const Text('Подбери пару')),OutlinedButton(onPressed:()=>showPortions(context,widget.deck),child:const Text('По порциям'))]),
  const SizedBox(height:10),SegmentedButton<bool>(segments:const [ButtonSegment(value:false,label:Text('Слово первым')),ButtonSegment(value:true,label:Text('Перевод первым'))],selected:{widget.deck.rev},onSelectionChanged:(v)async{widget.deck.rev=v.first;await app.save();setState((){});}),
  TextField(onChanged:(v)=>setState(()=>query=v),decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Поиск в колоде')),
  Wrap(spacing:5,children:[for(final f in ['all','hard','new','learn','done'])ChoiceChip(label:Text({'all':'Все','hard':'Трудные','new':'Не изучено','learn':'Изучается','done':'Выучено'}[f]!),selected:filter==f,onSelected:(_)=>setState(()=>filter=f)),ActionChip(label:Text(level.isEmpty?'Уровень':level),onPressed:()async{final v=await selectLevel(context,allowEmpty:true);if(v!=null)setState(()=>level=v);}),ActionChip(label:Text(sort=='orig'?'Как добавлено':sort=='az'?'По алфавиту':'Сначала трудные'),onPressed:()=>setState(()=>sort=sort=='orig'?'az':sort=='az'?'hard':'orig'))]),
  Row(children:[const Text('Слова',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),const Spacer(),TextButton(onPressed:()=>setState(()=>selecting=!selecting),child:Text(selecting?'Готово':'Выбрать'))]),
  if(selecting)Wrap(spacing:8,children:[TextButton(onPressed:()=>setState(()=>selected.addAll(visible.map((c)=>c.id))),child:const Text('Выбрать все')),TextButton(onPressed:()=>bulkAction('level'),child:const Text('Уровень')),TextButton(onPressed:()=>bulkAction('move'),child:const Text('Переместить')),TextButton(onPressed:()=>bulkAction('delete'),child:const Text('Удалить'))]),
  if(visible.isEmpty)const Padding(padding:EdgeInsets.all(28),child:Text('Слова не найдены.',textAlign:TextAlign.center)),
  for(final c in visible)Card(child:ListTile(onLongPress:()=>setState(()=>selected.add(c.id)),onTap:()=>selecting?setState(()=>selected.contains(c.id)?selected.remove(c.id):selected.add(c.id)):showCardMenu(context,c,widget.deck,editCard,()=>setState((){})),leading:selecting?Checkbox(value:selected.contains(c.id),onChanged:(v)=>setState(()=>v==true?selected.add(c.id):selected.remove(c.id))):Icon(c.st==1?Icons.check_circle:c.st==2?Icons.error_outline:Icons.circle_outlined,color:c.st==1?Colors.green:c.st==2?Colors.orange:null),title:Text(c.en,style:const TextStyle(fontWeight:FontWeight.w800)),subtitle:Text('${c.tr}${c.lvl==null?'':' · ${c.lvl}'}${c.hard?' · трудное':''}',maxLines:2,overflow:TextOverflow.ellipsis),trailing:IconButton(onPressed:()=>speak(c.en),icon:const Icon(Icons.volume_up))))
 ])));
}

Future<void> showPortions(BuildContext context, WordDeck deck) async {
  final choice = await showModalBottomSheet<String>(context: context, builder: (c) => SafeArea(child: ListView(shrinkWrap: true, children: [
    const ListTile(title: Text('По порциям', style: TextStyle(fontWeight: FontWeight.w900))),
    ListTile(title: const Text('20 новых слов'), subtitle: Text('Не изучено: ${deck.cards.where((x) => x.st == 0).length}'), onTap: () => Navigator.pop(c, 'new')),
    for (var start = 0; start < deck.cards.length; start += 50) ListTile(title: Text('Слова ${start + 1}–${min(start + 50, deck.cards.length)}'), onTap: () => Navigator.pop(c, '$start')),
  ])));
  if (choice == null) return;
  final cards = choice == 'new' ? deck.cards.where((c) => c.st == 0).take(20).toList() : deck.cards.skip(int.parse(choice)).take(50).toList();
  if (context.mounted) launchStudy(context, cards, deck: deck);
}

Future<String?> selectLevel(BuildContext context,{bool allowEmpty=false})=>showModalBottomSheet<String>(context:context,builder:(c)=>ListView(shrinkWrap:true,children:[if(allowEmpty)ListTile(title:const Text('Все уровни'),onTap:()=>Navigator.pop(c,'')),for(final l in levels)ListTile(title:Text(l),onTap:()=>Navigator.pop(c,l))]));
Future<void> showCardMenu(BuildContext context,WordCard card,WordDeck deck,Future<void> Function(WordCard?) edit,VoidCallback refresh)async{final a=await showModalBottomSheet<String>(context:context,builder:(c)=>SafeArea(child:Wrap(children:[ListTile(title:Text(card.en,style:const TextStyle(fontWeight:FontWeight.w900))),ListTile(leading:const Icon(Icons.volume_up),title:const Text('Озвучить'),onTap:()=>Navigator.pop(c,'speak')),ListTile(leading:const Icon(Icons.flag),title:Text(card.hard?'Снять отметку «трудное»':'Отметить трудным'),onTap:()=>Navigator.pop(c,'hard')),ListTile(leading:const Icon(Icons.layers),title:const Text('Изменить уровень'),onTap:()=>Navigator.pop(c,'level')),ListTile(leading:const Icon(Icons.edit),title:const Text('Редактировать'),onTap:()=>Navigator.pop(c,'edit')),ListTile(leading:const Icon(Icons.delete_outline),title:const Text('Удалить'),onTap:()=>Navigator.pop(c,'delete'))])));if(a=='speak')speak(card.en);if(a=='hard'){card.hard=!card.hard;await app.save();refresh();}if(a=='level'){final l=await selectLevel(context,allowEmpty:true);if(l!=null){card.lvl=l.isEmpty?null:l;await app.save();refresh();}}if(a=='edit'){await edit(card);refresh();}if(a=='delete'&&await askConfirm(context,'Удалить карточку?','${card.en} — ${card.tr}')){deck.cards.remove(card);await app.save();refresh();}}

class DeckEditorPage extends StatefulWidget{const DeckEditorPage({super.key,required this.deck});final WordDeck deck;@override State<DeckEditorPage> createState()=>_DeckEditorPageState();}
class _DeckEditorPageState extends State<DeckEditorPage>{late TextEditingController name;late List<_EditRow> rows;@override void initState(){super.initState();name=TextEditingController(text:widget.deck.name);rows=widget.deck.cards.map((c)=>_EditRow.from(c)).toList();} @override void dispose(){name.dispose();for(final r in rows)r.dispose();super.dispose();}
 Future<void> addRow()async{setState(()=>rows.insert(0,_EditRow()));}
 Future<void> saveAll()async{if(name.text.trim().isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Введите название колоды')));return;}final next=<WordCard>[];for(final r in rows){final en=r.en.text.trim(),tr=r.tr.text.trim();if(en.isEmpty||tr.isEmpty)continue;final c=r.original??WordCard(id:uid());c.en=en;c.tr=tr;c.ex=r.ex.text.trim();c.note=r.note.text.trim();c.img=r.image;c.lvl=r.level;next.add(c);}widget.deck.name=name.text.trim();widget.deck.cards=next;await app.save();if(mounted)Navigator.pop(context);}
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Редактировать колоду'),leading:IconButton(onPressed:()=>Navigator.pop(context),icon:const Icon(Icons.arrow_back)),actions:[IconButton(onPressed:addRow,icon:const Icon(Icons.add)),TextButton(onPressed:saveAll,child:const Text('Сохранить'))]),body:ListView(padding:const EdgeInsets.all(16),children:[TextField(controller:name,decoration:const InputDecoration(labelText:'Название колоды')),Text('Слова (${rows.length})',style:const TextStyle(fontSize:18,fontWeight:FontWeight.w900)),for(final r in rows)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(children:[Row(children:[Expanded(child:Text(r.original?.en??'Новое слово',style:const TextStyle(fontWeight:FontWeight.w800))),PopupMenuButton<String>(onSelected:(v)async{if(v=='level'){final l=await selectLevel(context,allowEmpty:true);if(l!=null)setState(()=>r.level=l.isEmpty?null:l);}if(v=='photo'){final f=await ImagePicker().pickImage(source:ImageSource.gallery,imageQuality:80,maxWidth:1000);if(f!=null){final bytes=await f.readAsBytes();if(mounted)setState(()=>r.image=base64Encode(bytes));}}if(v=='removePhoto')setState(()=>r.image=null);if(v=='delete')setState(()=>rows.remove(r));},itemBuilder:(_)=>[const PopupMenuItem(value:'level',child:Text('Уровень')),const PopupMenuItem(value:'photo',child:Text('Добавить фото')),if(r.image!=null)const PopupMenuItem(value:'removePhoto',child:Text('Убрать фото')),const PopupMenuItem(value:'delete',child:Text('Удалить слово'))])]),TextField(controller:r.en,decoration:const InputDecoration(labelText:'Слово')),TextField(controller:r.tr,decoration:const InputDecoration(labelText:'Перевод')),TextField(controller:r.ex,decoration:const InputDecoration(labelText:'Пример')),TextField(controller:r.note,decoration:const InputDecoration(labelText:'Заметка')),if(r.level!=null)Align(alignment:Alignment.centerLeft,child:Chip(label:Text(r.level!))),if(r.image!=null)Image.memory(base64Decode(r.image!.split(',').last),height:90)])))]));}
class _EditRow{_EditRow({this.original}):en=TextEditingController(text:original?.en??''),tr=TextEditingController(text:original?.tr??''),ex=TextEditingController(text:original?.ex??''),note=TextEditingController(text:original?.note??''),image=original?.img,level=original?.lvl;factory _EditRow.from(WordCard c)=>_EditRow(original:c);final WordCard? original;final TextEditingController en,tr,ex,note;String? image,level;void dispose(){en.dispose();tr.dispose();ex.dispose();note.dispose();}}

class StudyPage extends StatefulWidget{const StudyPage({super.key,required this.cards,this.deck,required this.mode});final List<WordCard> cards;final WordDeck? deck;final String mode;@override State<StudyPage> createState()=>_StudyPageState();}
class _StudyPageState extends State<StudyPage>{int index=0,known=0,wrong=0;bool flipped=false;String answerText='';bool? checked;List<String> options=[];int? picked;final history=<({WordCard card,Map<String,dynamic> old,bool known,String date,String? given})>[];final results=<({String id,bool known,String? given})>[];WordCard get card=>widget.cards[index];bool get reverse=>widget.deck?.rev??(app.store.decks.any((d)=>d.rev&&d.cards.contains(card)));String get front=>reverse?card.tr:card.en;String get back=>reverse?card.en:card.tr;
 @override void initState(){super.initState();if(widget.mode=='test')_makeOptions();if(app.store.settings['auto']==true&&widget.mode!='test'&&widget.mode!='write'&&widget.cards.isNotEmpty)WidgetsBinding.instance.addPostFrameCallback((_)=>speak(widget.cards.first.en));}
 void _makeOptions(){final vals=app.allCards.map((c)=>reverse?c.en:c.tr).where((x)=>x!=back).toSet().toList()..shuffle();options=[...vals.take(3),back]..shuffle();picked=null;}
 Future<void> _grade(bool yes,{String? given})async{final c=card;history.add((card:c,old:Map<String,dynamic>.from(c.toJson()),known:yes,date:dayKey(),given:given));results.add((id:c.id,known:yes,given:given));await app.grade(c,yes,clearHard:widget.mode=='hard');if(yes)known++;else wrong++;if(!mounted)return;setState((){index++;flipped=false;checked=null;answerText='';picked=null;});if(index<widget.cards.length&&widget.mode=='test')_makeOptions();if(index<widget.cards.length&&app.store.settings['auto']==true&&widget.mode!='test'&&widget.mode!='write')speak(widget.cards[index].en);}
 Future<void> _undo()async{if(history.isEmpty||index==0)return;final h=history.removeLast();results.removeLast();await app.undoGrade(h.card,h.old,h.known,h.date);if(h.known)known--;else wrong--;if(!mounted)return;setState((){index--;flipped=false;checked=null;answerText='';});if(widget.mode=='test')_makeOptions();}
 String _norm(String s)=>s.toLowerCase().replaceAll(RegExp(r'\s+'),' ').trim();
 bool _matches(String s)=>card.en.split(RegExp(r'[/,;]')).any((x)=>_norm(x)==_norm(s))||_norm(card.en)==_norm(s);
 @override Widget build(BuildContext context){final finished=index>=widget.cards.length;return Scaffold(appBar:AppBar(title:Text(finished?'Результат':'${index+1} / ${widget.cards.length}'),leading:IconButton(onPressed:()=>Navigator.pop(context),icon:const Icon(Icons.close)),actions:[if(!finished&&history.isNotEmpty)IconButton(onPressed:_undo,icon:const Icon(Icons.undo))]),body:finished?_result():Padding(padding:const EdgeInsets.all(18),child:Column(children:[LinearProgressIndicator(value:index/widget.cards.length),const SizedBox(height:20),Expanded(child:widget.mode=='test'?_testBody():widget.mode=='write'?_writeBody():_flashBody()),if(widget.mode=='all'||widget.mode=='due'||widget.mode=='hard')Row(children:[Expanded(child:FilledButton(onPressed:()=>_grade(false),style:FilledButton.styleFrom(backgroundColor:Colors.deepOrange),child:const Text('Не знаю'))),const SizedBox(width:12),Expanded(child:FilledButton(onPressed:()=>_grade(true),style:FilledButton.styleFrom(backgroundColor:Colors.green),child:const Text('Знаю')))])])));}
 Widget _flashBody()=>GestureDetector(onTap:()=>setState(()=>flipped=!flipped),onHorizontalDragEnd:(d){final v=d.primaryVelocity??0;if(v.abs()>150)_grade(v>0);},child:AnimatedContainer(duration:const Duration(milliseconds:350),width:double.infinity,padding:const EdgeInsets.all(24),decoration:BoxDecoration(color:flipped?const Color(0xFF212243):const Color(0xFF2E3856),borderRadius:BorderRadius.circular(28)),child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[Text(flipped?'ПЕРЕВОД':'СЛОВО / ФРАЗА',style:const TextStyle(color:Colors.white60)),const SizedBox(height:28),Text(flipped?back:front,textAlign:TextAlign.center,style:const TextStyle(color:Colors.white,fontSize:34,fontWeight:FontWeight.w800)),if(flipped&&card.img!=null)Padding(padding:const EdgeInsets.all(12),child:Image.memory(base64Decode(card.img!.split(',').last),height:130,errorBuilder:(_,__,___)=>const SizedBox())),if(flipped&&card.ex.isNotEmpty)Text(card.ex,style:const TextStyle(color:Colors.white70,fontStyle:FontStyle.italic)),if(flipped&&card.note.isNotEmpty)Text(card.note,style:const TextStyle(color:Colors.white70)),if(card.lvl!=null)Chip(label:Text(card.lvl!)),IconButton(onPressed:()=>speak(card.en),icon:const Icon(Icons.volume_up,color:Colors.white)),const Text('Нажмите, чтобы перевернуть',style:TextStyle(color:Colors.white54))])));
 Widget _testBody()=>ListView(children:[const SizedBox(height:25),Text(front,textAlign:TextAlign.center,style:const TextStyle(fontSize:30,fontWeight:FontWeight.w900)),const SizedBox(height:18),for(var i=0;i<options.length;i++)Padding(padding:const EdgeInsets.only(bottom:8),child:OutlinedButton(style:OutlinedButton.styleFrom(padding:const EdgeInsets.all(15),side:BorderSide(color:picked==i?Theme.of(context).colorScheme.primary:Colors.transparent)),onPressed:picked!=null?null:()=>setState(()=>picked=i),child:Text(options[i]))),if(picked!=null)Column(children:[Text(options[picked!]==back?'Верно':'Правильный ответ: $back'),FilledButton(onPressed:()=>_grade(options[picked!]==back,given:options[picked!]==back?null:options[picked!]),child:const Text('Дальше'))])]);
 Widget _writeBody()=>ListView(children:[const SizedBox(height:25),const Text('Напишите по-английски',textAlign:TextAlign.center),const SizedBox(height:12),Text(card.tr,style:const TextStyle(fontSize:30,fontWeight:FontWeight.w900),textAlign:TextAlign.center),TextField(onChanged:(v)=>answerText=v,decoration:const InputDecoration(hintText:'Ваш ответ'),onSubmitted:(_)=>_checkWrite()),if(checked==null)FilledButton(onPressed:_checkWrite,child:const Text('Проверить'))else Column(children:[Text(checked!?'Верно':'Правильно: ${card.en}'),FilledButton(onPressed:()=>_grade(checked!,given:checked!?null:answerText),child:const Text('Дальше'))])]);
 void _checkWrite(){final ok=_matches(answerText);setState(()=>checked=ok);speak(card.en);}
 Widget _result(){
   final wrongResults=results.where((r)=>!r.known).toList();
   final total=known+wrong,pct=total==0?0:(known/total*100).round();
   final phrase=pct>=90?'Отлично!':pct>=70?'Хорошо!':pct>=40?'Неплохо, но стоит повторить':'Нужно повторить';
   final log=app.logFor(),done=(log['k'] as int)+(log['d'] as int),goal=(app.store.settings['goal'] as num?)?.toInt()??20;
   final dueDays=<int,int>{};final now=DateTime.now().millisecondsSinceEpoch;
   for(final r in results.where((x)=>x.known)){final c=app.card(r.id);if(c==null||c.due==0)continue;final days=max(1,((c.due-now)/86400000).round()).toInt();dueDays[days]=(dueDays[days]??0)+1;}
   final schedule=dueDays.keys.toList()..sort();
   return ListView(padding:const EdgeInsets.all(22),children:[
     Center(child:SizedBox(width:150,height:150,child:Stack(alignment:Alignment.center,children:[
       SizedBox.expand(child:CircularProgressIndicator(value:pct/100,strokeWidth:9,backgroundColor:Theme.of(context).colorScheme.primary.withOpacity(.18))),
       Text('$pct%',style:const TextStyle(fontSize:34,fontWeight:FontWeight.w900)),
     ]))),
     Text(phrase,textAlign:TextAlign.center,style:const TextStyle(fontSize:26,fontWeight:FontWeight.w900)),
     Text('$known из $total верно',textAlign:TextAlign.center,style:const TextStyle(color:Colors.grey)),
     const SizedBox(height:12),
     Row(children:[Expanded(child:_metric(known.toString(),'Знаю')),Expanded(child:_metric(wrong.toString(),'Не знаю')),Expanded(child:_metric(total.toString(),'Всего'))]),
     Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
       Row(children:[const Expanded(child:Text('Цель на сегодня',style:TextStyle(fontWeight:FontWeight.w900))),Text('$done / $goal')]),
       LinearProgressIndicator(value:(done/goal).clamp(0,1).toDouble()),
       const SizedBox(height:6),Text('${done>=goal?'Цель выполнена! · ':''}Серия: ${app.streak} дней',style:const TextStyle(color:Colors.grey)),
     ]))),
     if(wrong>0||schedule.isNotEmpty)Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
       const Text('Когда слова вернутся',style:TextStyle(fontWeight:FontWeight.w900)),
       if(wrong>0)Text('Через 10 минут: $wrong'),
       for(final d in schedule)Text('${d==1?'Завтра':'Через $d дней'}: ${dueDays[d]}'),
     ]))),
     if(wrongResults.isNotEmpty)const Text('Ошибки',style:TextStyle(fontSize:20,fontWeight:FontWeight.w900)),
     for(final r in wrongResults)ListTile(title:Text(app.card(r.id)?.en??''),subtitle:Text('${app.card(r.id)?.tr??''}${r.given==null?'':' · Ваш ответ: ${r.given}'}'),trailing:IconButton(onPressed:(){final c=app.card(r.id);if(c!=null)speak(c.en);},icon:const Icon(Icons.volume_up))),
     if(wrongResults.isNotEmpty)FilledButton(onPressed:()=>launchStudy(context,wrongResults.map((r)=>app.card(r.id)).whereType<WordCard>().toList(),deck:widget.deck),child:Text('Повторить ошибки (${wrongResults.length})')),
     if(widget.mode=='test')OutlinedButton(onPressed:()=>launchStudy(context,results.map((r)=>app.card(r.id)).whereType<WordCard>().toList(),deck:widget.deck,mode:'write'),child:const Text('Теперь напиши слово')),
     if(widget.mode!='test'&&widget.mode!='write')OutlinedButton(onPressed:()=>launchStudy(context,results.map((r)=>app.card(r.id)).whereType<WordCard>().toList(),deck:widget.deck,mode:'test'),child:const Text('Теперь тест')),
     OutlinedButton(onPressed:()=>Navigator.pop(context),child:const Text('Готово')),
   ]);
 }

}

class LevelsPage extends StatelessWidget{const LevelsPage({super.key});@override Widget build(BuildContext context){final all=app.allCards;return Scaffold(appBar:AppBar(title:const Text('Уровни')),body:ListView(children:[Padding(padding:const EdgeInsets.all(16),child:Text('Изучайте карточки по уровню CEFR из всех колод.')),for(final l in levels)Builder(builder:(context){final cards=all.where((c)=>c.lvl==l).toList();return ListTile(title:Text(l,style:const TextStyle(fontWeight:FontWeight.w800)),subtitle:Text('${cards.length} ${pluralCards(cards.length)}'),trailing:const Icon(Icons.chevron_right),enabled:cards.isNotEmpty,onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>LevelDetailPage(level:l,cards:cards))));})]));}}
class LevelDetailPage extends StatelessWidget{const LevelDetailPage({super.key,required this.level,required this.cards});final String level;final List<WordCard> cards;@override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(level)),body:ListView(padding:const EdgeInsets.all(16),children:[for(final mode in ['all','test','write'])ListTile(title:Text({'all':'Карточки','test':'Тест','write':'Напиши слово'}[mode]!),onTap:()=>launchStudy(context,cards,mode:mode)),const Divider(),for(final c in cards)ListTile(title:Text(c.en),subtitle:Text(c.tr))]));}

class MatchPage extends StatefulWidget{const MatchPage({super.key,required this.deck});final WordDeck deck;@override State<MatchPage> createState()=>_MatchPageState();}
class _MatchPageState extends State<MatchPage>{int pairs=6,penalty=2;String pool='all',mode='norm';bool markHard=false,paused=false,over=false;List<WordCard> source=[],current=[];List<List<WordCard>> rounds=[];List<_PairTile> tiles=[];List<({int ms,int errors})> roundResults=[];int round=0,matched=0,errors=0,selected=-1,badA=-1,badB=-1;int elapsedPenalty=0;DateTime started=DateTime.now(),pauseAt=DateTime.now();Timer? timer;int seconds=0;Map<String,int> mistakes={};
 @override void initState(){super.initState();final s=app.store.settings['mm'];if(s is Map){pairs=(s['n'] as num?)?.toInt()??6;penalty=(s['pen'] as num?)?.toInt()??2;pool=(s['p']??'all').toString();mode=(s['m']??'norm').toString();markHard=s['h']==1;} }
 @override void dispose(){timer?.cancel();super.dispose();}
 void _start(){source=widget.deck.cards.where((c)=>pool=='hard'?c.hard:pool=='new'?c.st==0:pool=='weak'?c.bad>0:true).toList()..shuffle();if(source.length<2){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('В выбранном наборе меньше двух слов')));return;}rounds=[];if(mode=='norm'){for(var i=0;i<source.length;i+=pairs){rounds.add(source.skip(i).take(pairs).toList());}if(rounds.length>1&&rounds.last.length<2){rounds[rounds.length-2].addAll(rounds.removeLast());}}round=0;matched=0;errors=0;elapsedPenalty=0;roundResults=[];badA=-1;badB=-1;mistakes={};seconds=0;started=DateTime.now();over=false;paused=false;_newRound();timer?.cancel();timer=Timer.periodic(const Duration(milliseconds:100),(_){if(!paused&&!over&&mounted)setState(()=>seconds=DateTime.now().difference(started).inSeconds+elapsedPenalty);if(mode=='min'&&DateTime.now().difference(started).inSeconds+elapsedPenalty>=60){_finish();}});setState(()=>over=false);}
 void _newRound(){badA=-1;badB=-1;if(mode=='min'){source.shuffle();current=source.take(min(pairs,source.length).toInt()).toList();}else{current=rounds[round];}tiles=[];for(final c in current){tiles.add(_PairTile(c.id,c.en,true));tiles.add(_PairTile(c.id,c.tr,false));}tiles.shuffle();selected=-1;}
 void _finish(){if(over)return;over=true;timer?.cancel();final elapsed=DateTime.now().difference(started).inMilliseconds+elapsedPenalty*1000;if(mode=='min'){final old=widget.deck.bestMin;if(old==null||matched>old)widget.deck.bestMin=matched;}else if(current.length==pairs&&(rounds.length==1||round==rounds.length-1)){final key=pairs.toString();final old=widget.deck.bestT[key];if(old==null||elapsed<old)widget.deck.bestT[key]=elapsed;}app.save();if(mounted)setState((){});}
 void _choose(int i){
   if(paused||over||tiles[i].gone||selected==i)return;
   if(selected<0){setState(()=>selected=i);return;}
   final a=tiles[selected],b=tiles[i];
   if(a.id==b.id&&a.english!=b.english){
     setState((){a.gone=true;b.gone=true;matched++;selected=-1;});
     if(app.store.settings['msnd']!=false)speak(app.card(a.id)?.en??'');
     if(tiles.every((x)=>x.gone)){if(mode=='min'){_newRound();setState((){});}else{_finishRound();}}
   }else{
     final first=selected,second=i;
     errors++;elapsedPenalty+=penalty;
     mistakes[a.id]=(mistakes[a.id]??0)+1;mistakes[b.id]=(mistakes[b.id]??0)+1;
     for(final id in [a.id,b.id]){final c=app.card(id);if(c!=null){c.bad++;if(markHard)c.hard=true;}}
     if(app.store.settings['vib']!=false)Vibration.vibrate(duration:60);
     setState((){badA=first;badB=second;selected=-1;});
     Future.delayed(const Duration(milliseconds:450),(){if(mounted)setState((){badA=-1;badB=-1;});});
     app.save();
   }
 }
 void _finishRound(){
   final elapsed=DateTime.now().difference(started).inMilliseconds+elapsedPenalty*1000;
   roundResults.add((ms:elapsed,errors:errors));
   if(round==rounds.length-1){_finish();}
   else{showDialog<void>(context:context,builder:(c)=>AlertDialog(title:Text('Раунд ${round+1} завершён'),content:Text('Время: ${(elapsed/1000).toStringAsFixed(2)} с · ошибок: $errors'),actions:[FilledButton(onPressed:(){Navigator.pop(c);setState((){round++;_newRound();});},child:const Text('Следующий раунд'))]));}
 }
 @override Widget build(BuildContext context) {
   return Scaffold(
     appBar: AppBar(
       title: const Text('Подбери пару'),
       actions: [
         if (!over && tiles.isNotEmpty) IconButton(
           onPressed: () => setState(() {
             if (!paused) { pauseAt = DateTime.now(); paused = true; }
             else { started = started.add(DateTime.now().difference(pauseAt)); paused = false; }
           }),
           icon: Icon(paused ? Icons.play_arrow : Icons.pause),
         ),
         if (!over && tiles.isNotEmpty) IconButton(onPressed: _start, icon: const Icon(Icons.refresh)),
       ],
     ),
     body: over ? _results() : tiles.isEmpty ? _setupView() : paused ? Center(
       child: Column(mainAxisSize: MainAxisSize.min, children: [
         const Text('Пауза', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
         FilledButton(onPressed: () => setState(() {
           started = started.add(DateTime.now().difference(pauseAt)); paused = false;
         }), child: const Text('Продолжить')),
       ]),
     ) : _gameView(),
   );
 }
 Widget _setupView() => ListView(padding: const EdgeInsets.all(18), children: [
   const Text('Настройки игры', style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900)),
   const SizedBox(height: 18), const Text('Режим'),
   Wrap(children: [
     ChoiceChip(label: const Text('Обычный'), selected: mode == 'norm', onSelected: (_) => setState(() => mode = 'norm')),
     ChoiceChip(label: const Text('Минута'), selected: mode == 'min', onSelected: (_) => setState(() => mode = 'min')),
   ]),
   const SizedBox(height: 12), const Text('Пар в раунде'),
   Wrap(children: [for (final n in [4, 6, 8, 10]) ChoiceChip(label: Text('$n'), selected: pairs == n, onSelected: (_) => setState(() => pairs = n))]),
   const SizedBox(height: 12), const Text('Слова'),
   Wrap(children: [for (final p in ['all', 'hard', 'new', 'weak']) ChoiceChip(label: Text({'all':'Все','hard':'Трудные','new':'Новые','weak':'Слабые'}[p]!), selected: pool == p, onSelected: (_) => setState(() => pool = p))]),
   SwitchListTile(value: markHard, onChanged: (v) => setState(() => markHard = v), title: const Text('Отмечать ошибки как трудные')),
   Text('Штраф за ошибку: $penalty сек.'),
   Slider(value: penalty.toDouble(), min: 1, max: 5, divisions: 4, onChanged: (v) => setState(() => penalty = v.round())),
   Text('Рекорд: ${mode == 'min' ? (widget.deck.bestMin?.toString() ?? '—') : (widget.deck.bestT[pairs.toString()] == null ? '—' : '${(widget.deck.bestT[pairs.toString()]! / 1000).toStringAsFixed(2)} с')}'),
   FilledButton(onPressed: () {
     app.store.settings['mm'] = {'n': pairs, 'pen': penalty, 'p': pool, 'm': mode, 'h': markHard ? 1 : 0};
     app.save(); _start();
   }, child: const Text('Начать игру')),
 ]);
 Widget _gameView() => ListView(padding: const EdgeInsets.all(16), children: [
   Text('${mode == 'min' ? 'Осталось' : 'Время'}: ${mode == 'min' ? (60 - seconds).clamp(0, 60) : seconds} с  ·  пар: $matched  ·  ошибок: $errors', textAlign: TextAlign.center),
   const SizedBox(height: 12),
   GridView.count(
     shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: 2, childAspectRatio: 1.45,
     children: [
       for (var i = 0; i < tiles.length; i++) Padding(
         padding: const EdgeInsets.all(4),
         child: OutlinedButton(
           onPressed: tiles[i].gone ? null : () => _choose(i),
           style: OutlinedButton.styleFrom(backgroundColor: selected == i ? Theme.of(context).colorScheme.primaryContainer : null),
           child: tiles[i].gone ? const SizedBox() : Text(tiles[i].text, textAlign: TextAlign.center),
         ),
       ),
     ],
   ),
 ]);

 Widget _results(){final ids=mistakes.keys.toList()..sort((a,b)=>(mistakes[b]??0).compareTo(mistakes[a]??0));final record=mode=='min'?widget.deck.bestMin?.toString():widget.deck.bestT[pairs.toString()]==null?null:'${(widget.deck.bestT[pairs.toString()]!/1000).toStringAsFixed(2)} с';return ListView(padding:const EdgeInsets.all(22),children:[const Icon(Icons.emoji_events,size:60,color:Colors.amber),Text(mode=='min'?'$matched пар за минуту':'Игра завершена',textAlign:TextAlign.center,style:const TextStyle(fontSize:25,fontWeight:FontWeight.w900)),Text('$errors ошибок · рекорд: ${record??'—'}',textAlign:TextAlign.center),const SizedBox(height:18),if(mode=='norm'&&roundResults.length>1)const Text('Раунды',style:TextStyle(fontWeight:FontWeight.w900,fontSize:19)),if(mode=='norm'&&roundResults.length>1)for(var i=0;i<roundResults.length;i++)ListTile(title:Text('Раунд ${i+1}'),trailing:Text('${(roundResults[i].ms/1000).toStringAsFixed(2)} с · ошибок ${roundResults[i].errors}')),if(ids.isNotEmpty)const Text('Слова с ошибками',style:TextStyle(fontWeight:FontWeight.w900,fontSize:19)),for(final id in ids)ListTile(title:Text(app.card(id)?.en??''),subtitle:Text(app.card(id)?.tr??''),trailing:Text('×${mistakes[id]}')),if(ids.isNotEmpty)FilledButton(onPressed:()=>launchStudy(context,ids.map((id)=>app.card(id)).whereType<WordCard>().toList(),deck:widget.deck),child:const Text('Повторить ошибки')),FilledButton(onPressed:(){setState((){tiles=[];over=false;});},child:const Text('Настроить игру')),OutlinedButton(onPressed:()=>Navigator.pop(context),child:const Text('Готово'))]);}
}
class _PairTile{_PairTile(this.id,this.text,this.english);final String id,text;final bool english;bool gone=false;}

class StatsPage extends StatefulWidget {
  const StatsPage({super.key});
  @override State<StatsPage> createState() => _StatsPageState();
}
class _StatsPageState extends State<StatsPage> {
  int range = 7;
  @override Widget build(BuildContext context) {
    final cards = app.allCards;
    final known = cards.where((c) => c.st == 1).length;
    final hard = cards.where((c) => c.hard).length;
    var correct = 0, wrong = 0, active = 0;
    final days = <DateTime>[];
    for (var i = range - 1; i >= 0; i--) {
      final date = DateTime.now().subtract(Duration(days: i));
      days.add(date);
      final log = app.logFor(dayKey(date));
      correct += log['k'] as int;
      wrong += log['d'] as int;
      if ((log['k'] as int) + (log['d'] as int) > 0) active++;
    }
    final accuracy = correct + wrong == 0 ? 0 : (correct / (correct + wrong) * 100).round();
    final maxActivity = max(1, days.map((x) { final z = app.logFor(dayKey(x)); return (z['k'] as int) + (z['d'] as int); }).fold<int>(0, (a, b) => a > b ? a : b));
    final weak = cards.where((c) => c.bad > 0).toList()..sort((a, b) => b.bad.compareTo(a.bad));
    return Scaffold(appBar: AppBar(title: const Text('Статистика')), body: ListView(padding: const EdgeInsets.all(16), children: [
      Wrap(spacing: 6, children: [for (final n in [7, 30, 90]) ChoiceChip(label: Text('$n дней'), selected: range == n, onSelected: (_) => setState(() => range = n))]),
      GridView.count(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: 2, childAspectRatio: 1.55, children: [
        _metric(known.toString(), 'Выучено'), _metric(hard.toString(), 'Трудные'), _metric('$accuracy%', 'Точность'),
        _metric((correct + wrong).toString(), 'Ответов'), _metric(active.toString(), 'Дней с занятиями'), _metric(app.streak.toString(), 'Дней подряд')]),
      const SizedBox(height: 18), const Text('Активность', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
      Card(child: Padding(padding: const EdgeInsets.all(12), child: SizedBox(height: 145, child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (final date in days) Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 1), child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
          Builder(builder: (context) {
            final log = app.logFor(dayKey(date));
            final k = log['k'] as int, d = log['d'] as int, total = k + d;
            return Container(height: max(2, 105 * total / maxActivity).toDouble(), width: double.infinity, decoration: BoxDecoration(color: Colors.green.withOpacity(.9), borderRadius: BorderRadius.circular(4)), child: total == 0 ? null : Align(alignment: Alignment.topCenter, child: FractionallySizedBox(heightFactor: d / total, child: Container(decoration: const BoxDecoration(color: Colors.deepOrange, borderRadius: BorderRadius.vertical(top: Radius.circular(4)))))));
          }),
          Text(date.day.toString(), style: const TextStyle(fontSize: 9)),
        ])))
      ])))),
      const SizedBox(height: 18), Text(_monthName(DateTime.now().month), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)), _calendar(),
      const SizedBox(height: 18), const Text('По уровням', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
      for (final level in levels) ...[if (cards.any((c) => c.lvl == level)) _progressRow(level, cards.where((c) => c.lvl == level && c.st == 1).length, cards.where((c) => c.lvl == level).length)],
      const SizedBox(height: 18), const Text('По колодам', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
      for (final deck in app.store.decks) _progressRow(deck.name, deck.cards.where((c) => c.st == 1).length, deck.cards.length),
      const SizedBox(height: 18), const Text('Слабые слова', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
      if (weak.isEmpty) const Padding(padding: EdgeInsets.all(10), child: Text('Пока нет слов с ошибками.')),
      for (final c in weak.take(20)) ListTile(title: Text(c.en), subtitle: Text(c.tr), trailing: Text('×${c.bad}', style: const TextStyle(color: Colors.deepOrange, fontWeight: FontWeight.w800))),
      if (weak.isNotEmpty) FilledButton(onPressed: () => launchStudy(context, weak, mode: 'hard'), child: const Text('Повторить слабые слова')),
    ]));
  }
}
String _monthName(int month) => const ['Январь','Февраль','Март','Апрель','Май','Июнь','Июль','Август','Сентябрь','Октябрь','Ноябрь','Декабрь'][month - 1];
Widget _metric(String value, String label) => Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [Text(value, style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900)), Text(label)])));
Widget _progressRow(String title, int done, int total) => Padding(padding: const EdgeInsets.symmetric(vertical: 7), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children: [Expanded(child: Text(title)), Text('$done / $total')]), LinearProgressIndicator(value: total == 0 ? 0 : done / total)]));
Widget _calendar() {
  final now = DateTime.now(), first = DateTime(now.year, now.month, 1), days = DateTime(now.year, now.month + 1, 0).day, offset = (first.weekday + 6) % 7;
  return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
    Row(children: [for (final label in ['Пн','Вт','Ср','Чт','Пт','Сб','Вс']) Expanded(child: Center(child: Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey))))]),
    const SizedBox(height: 6), GridView.count(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: 7, children: [
      for (var i = 0; i < offset; i++) const SizedBox(),
      for (var day = 1; day <= days; day++) Builder(builder: (context) {
        final log = app.logFor(dayKey(DateTime(now.year, now.month, day))), active = (log['k'] as int) + (log['d'] as int) > 0;
        return Container(margin: const EdgeInsets.all(2), decoration: BoxDecoration(color: active ? Colors.green.withOpacity(.35) : null, borderRadius: BorderRadius.circular(8), border: day == now.day ? Border.all(color: Theme.of(context).colorScheme.primary) : null), child: Center(child: Text('$day', style: const TextStyle(fontSize: 11))));
      })
    ])
  ])));
}

Future<void> exportBackup(BuildContext context) async {
  final bytes = Uint8List.fromList(utf8.encode(app.store.encode()));
  final path = await FilePicker.saveFile(fileName: 'word-cards-backup.json', bytes: bytes);
  if (path != null) {
    app.store.settings['lastBackup'] = DateTime.now().millisecondsSinceEpoch;
    await app.save();
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Резервная копия сохранена')));
  }
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override State<SettingsPage> createState() => _SettingsPageState();
}
class _SettingsPageState extends State<SettingsPage> {
  Map<String, dynamic> get s => app.store.settings;
  Future<void> setValue(String key, dynamic value) async {
    s[key] = value; await app.save(); if (mounted) setState(() {});
  }
  Future<void> backup() => exportBackup(context);
  Future<void> restore() async {
    final file = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['json']);
    if (file.isEmpty) return;
    try {
      final data = Map<String, dynamic>.from(jsonDecode(utf8.decode(await file.single.readAsBytes())));
      if (data['decks'] is! List) throw const FormatException();
      if (await askConfirm(context, 'Восстановить копию?', 'Текущие данные будут заменены данными из файла.')) {
        app.store = WordStore.fromJson(data); await app.save(); await syncReminder();
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Данные восстановлены')));
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Не удалось прочитать файл копии')));
    }
  }
  Future<void> restoreFromPaste() async {
    final controller = TextEditingController();
    final accepted = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: const Text('Вставить резервную копию'),
      content: SizedBox(width: double.maxFinite, child: TextField(controller: controller, minLines: 5, maxLines: 10, decoration: const InputDecoration(hintText: 'Вставьте JSON резервной копии'))),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Отмена')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Продолжить'))],
    ));
    if (accepted == true) {
      try {
        final data = Map<String, dynamic>.from(jsonDecode(controller.text));
        if (data['decks'] is! List) throw const FormatException();
        if (await askConfirm(context, 'Восстановить копию?', 'Текущие данные будут заменены данными из вставленного JSON.')) {
          app.store = WordStore.fromJson(data); await app.save(); await syncReminder();
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Данные восстановлены')));
        }
      } catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Вставленный текст не является резервной копией Word Cards')));
      }
    }
    controller.dispose();
  }
  @override Widget build(BuildContext context) {
    final mm = s['mm'] as Map? ?? <String, dynamic>{};
    final notif = s['notif'] as Map? ?? <String, dynamic>{};
    final days = List<int>.from(notif['d'] as List? ?? [1,2,3,4,5,6,7]);
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('ОБУЧЕНИЕ', style: TextStyle(fontWeight: FontWeight.w900, color: Colors.grey)),
        SwitchListTile(value: s['shuffle'] != false, onChanged: (v) => setValue('shuffle', v), title: const Text('Перемешивать карточки'), subtitle: const Text('Порядок слов меняется при каждом занятии')),
        SwitchListTile(value: s['auto'] == true, onChanged: (v) => setValue('auto', v), title: const Text('Автоматическая озвучка')),
        ListTile(title: const Text('Цель на день'), trailing: DropdownButton<int>(value: (s['goal'] as num?)?.toInt() ?? 20, items: [10,20,50,100].map((v) => DropdownMenuItem(value: v, child: Text('$v'))).toList(), onChanged: (v) => setValue('goal', v))),
        const Divider(), const Text('НАПОМИНАНИЯ', style: TextStyle(fontWeight: FontWeight.w900, color: Colors.grey)),
        SwitchListTile(value: notif['on'] == true, onChanged: (v) async {
          final n = Map<String, dynamic>.from(notif); n['on'] = v; n['h'] ??= 20; n['m'] ??= 0; n['d'] ??= [1,2,3,4,5,6,7];
          s['notif'] = n; await app.save(); await syncReminder(); if (mounted) setState(() {});
        }, title: const Text('Ежедневное напоминание'), subtitle: const Text('Уведомление о повторении слов')),
        if (notif['on'] == true) ...[
          ListTile(title: const Text('Время'), trailing: TextButton(onPressed: () async {
            final time = await showTimePicker(context: context, initialTime: TimeOfDay(hour: (notif['h'] as num?)?.toInt() ?? 20, minute: (notif['m'] as num?)?.toInt() ?? 0));
            if (time != null) { notif['h'] = time.hour; notif['m'] = time.minute; await app.save(); await syncReminder(); setState(() {}); }
          }, child: Text('${((notif['h'] as num?)?.toInt() ?? 20).toString().padLeft(2, '0')}:${((notif['m'] as num?)?.toInt() ?? 0).toString().padLeft(2, '0')}'))),
          Wrap(children: [for (var i = 1; i <= 7; i++) FilterChip(label: Text(['','Пн','Вт','Ср','Чт','Пт','Сб','Вс'][i]), selected: days.contains(i), onSelected: (v) async {
            final updated = List<int>.from(days); if (v) { updated.add(i); } else if (updated.length > 1) { updated.remove(i); }
            notif['d'] = updated; await app.save(); await syncReminder(); setState(() {});
          })]),
          OutlinedButton(onPressed: () async {
            await notifications.show(7000, 'Пора повторить слова', 'Это тестовое уведомление Word Cards.', const NotificationDetails(android: AndroidNotificationDetails('word_cards_reminders', 'Напоминания Word Cards')));
          }, child: const Text('Проверить уведомление')),
        ],
        const Divider(), const Text('ОЗВУЧКА', style: TextStyle(fontWeight: FontWeight.w900, color: Colors.grey)),
        ListTile(title: const Text('Скорость речи'), trailing: DropdownButton<double>(value: ((s['vrate'] ?? .9) as num).toDouble(), items: const [DropdownMenuItem(value: .7, child: Text('Медленно')), DropdownMenuItem(value: .9, child: Text('Обычно')), DropdownMenuItem(value: 1.1, child: Text('Быстро'))], onChanged: (v) => setValue('vrate', v))),
        ListTile(title: const Text('Акцент'), trailing: DropdownButton<String>(value: s['vacc'] ?? 'en-US', items: const [DropdownMenuItem(value: 'en-US', child: Text('Американский')), DropdownMenuItem(value: 'en-GB', child: Text('Британский'))], onChanged: (v) => setValue('vacc', v))),
        OutlinedButton(onPressed: () => speak('Hello! Nice to meet you.'), child: const Text('Проверить звук')),
        const Divider(), const Text('ВНЕШНИЙ ВИД', style: TextStyle(fontWeight: FontWeight.w900, color: Colors.grey)),
        ListTile(title: const Text('Тема'), trailing: DropdownButton<String>(value: s['theme'] ?? 'dark', items: const [DropdownMenuItem(value: 'dark', child: Text('Тёмная')), DropdownMenuItem(value: 'light', child: Text('Светлая')), DropdownMenuItem(value: 'auto', child: Text('Как в телефоне'))], onChanged: (v) => setValue('theme', v))),
        Wrap(spacing: 12, runSpacing: 12, children: [for (final entry in palette.entries) InkWell(onTap: () => setValue('accent', entry.key), child: Container(width: 34, height: 34, decoration: BoxDecoration(color: entry.value, shape: BoxShape.circle, border: Border.all(color: s['accent'] == entry.key ? Colors.white : Colors.transparent, width: 3))))]),
        ListTile(title: const Text('Размер текста'), trailing: DropdownButton<String>(value: s['fs'] ?? 'md', items: const [DropdownMenuItem(value: 'sm', child: Text('Мелкий')), DropdownMenuItem(value: 'md', child: Text('Обычный')), DropdownMenuItem(value: 'lg', child: Text('Крупный'))], onChanged: (v) => setValue('fs', v))),
        const Divider(), const Text('ИГРЫ', style: TextStyle(fontWeight: FontWeight.w900, color: Colors.grey)),
        ListTile(title: const Text('Штраф за ошибку'), trailing: DropdownButton<int>(value: (mm['pen'] as num?)?.toInt() ?? 2, items: [1,2,3,5].map((v) => DropdownMenuItem(value: v, child: Text('$v с'))).toList(), onChanged: (v) async { final n = Map<String, dynamic>.from(mm); n['pen'] = v; await setValue('mm', n); })),
        ListTile(title: const Text('Пар в раунде'), trailing: DropdownButton<int>(value: (mm['n'] as num?)?.toInt() ?? 6, items: [4,6,8,10].map((v) => DropdownMenuItem(value: v, child: Text('$v'))).toList(), onChanged: (v) async { final n = Map<String, dynamic>.from(mm); n['n'] = v; await setValue('mm', n); })),
        SwitchListTile(value: s['vib'] != false, onChanged: (v) => setValue('vib', v), title: const Text('Вибрация при ошибке')),
        SwitchListTile(value: s['msnd'] != false, onChanged: (v) => setValue('msnd', v), title: const Text('Озвучка найденной пары')),
        const Divider(), const Text('ДАННЫЕ', style: TextStyle(fontWeight: FontWeight.w900, color: Colors.grey)),
        Text('Слов: ${app.total} · фото: ${app.allCards.where((c) => c.img != null).length}'),
        Builder(builder: (context) { final bytes = utf8.encode(app.store.encode()).length; final kb = (bytes / 1024).toStringAsFixed(1); return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Использовано примерно ' + kb + ' КБ из 5 МБ'),LinearProgressIndicator(value:(bytes / 5242880).clamp(0,1).toDouble())]); }),
        Builder(builder: (context) { final bytes = utf8.encode(app.store.encode()).length; final kb = (bytes / 1024).toStringAsFixed(1); return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Использовано примерно ' + kb + ' КБ из 5 МБ'),LinearProgressIndicator(value:(bytes / 5242880).clamp(0,1).toDouble())]); }),

        FilledButton(onPressed: backup, child: const Text('Сохранить резервную копию')),
        OutlinedButton(onPressed: restore, child: const Text('Восстановить из файла')),
        OutlinedButton(onPressed: () async {
          if (await askConfirm(context, 'Сбросить прогресс?', 'Слова, уровни и фотографии останутся. Прогресс и статистика будут обнулены.')) {
            for (final c in app.allCards) { c.st=0; c.hard=false; c.due=0; c.box=0; c.ok=0; c.bad=0; c.seen=0; }
            app.store.log.clear(); await app.save();
          }
        }, child: const Text('Сбросить прогресс')),
        OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: Colors.red), onPressed: () async {
          if (await askConfirm(context, 'Удалить все данные?', 'Будут удалены все колоды, слова, фотографии и статистика. Настройки сохранятся.')) {
            app.store.decks.clear(); app.store.log.clear(); await app.save(); if (mounted) Navigator.pop(context);
          }
        }, child: const Text('Удалить все данные')),
        const SizedBox(height: 16), const Text('Word Cards · нативное офлайн-приложение'),
      ]),
    );
  }
}