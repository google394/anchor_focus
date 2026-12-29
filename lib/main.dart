import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

const MethodChannel _native = MethodChannel('anchor');
const Color _accent = Color(0xFF64E6C3);
const Color _deepNavy = Color(0xFF07151D);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(AnchorApp(prefs: prefs));
}

class AnchorApp extends StatefulWidget {
  const AnchorApp({required this.prefs, super.key});

  final SharedPreferences prefs;

  @override
  State<AnchorApp> createState() => _AnchorAppState();
}

class _AnchorAppState extends State<AnchorApp> {
  late bool _darkMode = widget.prefs.getBool('darkMode') ?? true;

  Future<void> _toggleTheme() async {
    setState(() => _darkMode = !_darkMode);
    await widget.prefs.setBool('darkMode', _darkMode);
  }

  ThemeData _theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF32BFA5),
      brightness: brightness,
      surface: dark ? const Color(0xFF10232C) : Colors.white,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor:
          dark ? _deepNavy : const Color(0xFFF2F7F6),
      appBarTheme: AppBarTheme(
        backgroundColor: dark ? _deepNavy : const Color(0xFFF2F7F6),
        foregroundColor: dark ? Colors.white : const Color(0xFF10232C),
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: dark ? const Color(0xFF10232C) : Colors.white,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? const Color(0xFF172F3A) : const Color(0xFFE8F0EE),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: _accent, width: 1.5),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: dark ? const Color(0xFF0C2029) : Colors.white,
        indicatorColor: dark
            ? _accent.withValues(alpha: 0.18)
            : const Color(0xFFD7F4EC),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          );
        }),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Anchor Focus',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      themeMode: _darkMode ? ThemeMode.dark : ThemeMode.light,
      home: HomeScreen(
        prefs: widget.prefs,
        darkMode: _darkMode,
        onToggleTheme: _toggleTheme,
      ),
    );
  }
}

class FocusTask {
  FocusTask({required this.title, this.done = false});

  final String title;
  bool done;

  Map<String, Object> toJson() => {'title': title, 'done': done};

  static FocusTask fromJson(dynamic value) {
    if (value is String) return FocusTask(title: value);
    if (value is Map) {
      return FocusTask(
        title: (value['title'] ?? value['t'] ?? '').toString(),
        done: value['done'] == true,
      );
    }
    return FocusTask(title: '');
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    required this.prefs,
    required this.darkMode,
    required this.onToggleTheme,
    super.key,
  });

  final SharedPreferences prefs;
  final bool darkMode;
  final Future<void> Function() onToggleTheme;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with WidgetsBindingObserver {
  late final SharedPreferences _prefs = widget.prefs;
  final TextEditingController _taskController = TextEditingController();
  final TextEditingController _appSearchController = TextEditingController();

  int _tab = 0;
  int _minutes = 25;
  int _goal = 120;
  int _sessionEnd = 0;
  bool _strictMode = false;
  bool _haptics = true;
  bool _permissionsGranted = false;
  bool _loading = true;
  String _appSearch = '';
  String? _nativeError;

  final List<FocusTask> _tasks = [];
  final List<Map<String, String>> _apps = [];
  final Set<String> _blocked = {};
  final Map<String, int> _dailyLimits = {};
  final Map<String, int> _history = {};
  Timer? _ticker;

  int get _now => DateTime.now().millisecondsSinceEpoch;
  bool get _running => _sessionEnd > _now;
  int get _remainingSeconds =>
      _running ? ((_sessionEnd - _now) / 1000).ceil() : _minutes * 60;
  String _dayKey(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  int get _todayMinutes => _history[_dayKey(DateTime.now())] ?? 0;

  int get _streak {
    var offset = _todayMinutes > 0 ? 0 : 1;
    var count = 0;
    while (true) {
      final date = DateTime.now().subtract(Duration(days: offset));
      if ((_history[_dayKey(date)] ?? 0) <= 0) break;
      count++;
      offset++;
    }
    return count;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _taskController.dispose();
    _appSearchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshPermissions();
      _syncNative();
      _onTick();
    }
  }

  Future<void> _load() async {
    try {
      final raw = _prefs.getString('data');
      if (raw != null) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final savedMinutes = (decoded['mins'] as num?)?.toInt() ?? 25;
          _minutes = [15, 25, 45, 60, 90].contains(savedMinutes) ? savedMinutes : 25;
          _goal = ((decoded['goal'] as num?)?.toInt() ?? 120).clamp(30, 360).toInt();
          _sessionEnd = (decoded['until'] as num?)?.toInt() ?? 0;
          _strictMode = decoded['strict'] == true;

          final savedBlocked = decoded['blocked'];
          if (savedBlocked is List) {
            _blocked.addAll(savedBlocked.map((item) => item.toString()));
          }

          final savedLimits = decoded['limits'];
          if (savedLimits is Map) {
            for (final entry in savedLimits.entries) {
              final value = entry.value;
              if (value is num && value > 0) {
                _dailyLimits[entry.key.toString()] = value.toInt();
              }
            }
          }

          final savedHistory = decoded['history'];
          if (savedHistory is Map) {
            for (final entry in savedHistory.entries) {
              if (entry.value is num) {
                _history[entry.key.toString()] =
                    (entry.value as num).toInt();
              }
            }
          }

          final savedTasks = decoded['tasks'];
          if (savedTasks is List) {
            _tasks.addAll(savedTasks.map(FocusTask.fromJson).where(
                  (task) => task.title.trim().isNotEmpty,
                ));
          }
        }
      }
      _haptics = _prefs.getBool('haptics') ?? true;
      await _loadApps();
      await _refreshPermissions();
      await _syncNative();
    } catch (error) {
      _nativeError = 'Some settings could not be loaded. You can still use the timer.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadApps() async {
    try {
      final result = await _native.invokeMethod<List<dynamic>>('apps');
      if (result != null) {
        _apps
          ..clear()
          ..addAll(result.whereType<Map>().map((item) => {
                'id': (item['id'] ?? '').toString(),
                'name': (item['name'] ?? 'Unknown app').toString(),
              }).where((item) => item['id']!.isNotEmpty));
        final availableIds = _apps.map((app) => app['id']!).toSet();
        _blocked.removeWhere((id) => !availableIds.contains(id));
        _dailyLimits.removeWhere((id, _) => !availableIds.contains(id));
      }
    } on PlatformException catch (error) {
      _nativeError = 'App list unavailable: ${error.message ?? error.code}';
    } on MissingPluginException {
      _nativeError = 'The Android blocker is not connected in this build.';
    }
  }

  Future<void> _refreshPermissions() async {
    try {
      final value = await _native.invokeMethod<bool>('allowed');
      if (mounted) setState(() => _permissionsGranted = value ?? false);
    } on PlatformException {
      if (mounted) setState(() => _permissionsGranted = false);
    } on MissingPluginException {
      if (mounted) setState(() => _permissionsGranted = false);
    }
  }

  Future<void> _syncNative() async {
    try {
      await _native.invokeMethod('update', {
        'until': _sessionEnd,
        'blocked': _blocked.toList(),
        'limits': _dailyLimits,
      });
      _nativeError = null;
    } on PlatformException catch (error) {
      _nativeError = 'Phone blocking could not update: ${error.message ?? error.code}';
    } on MissingPluginException {
      _nativeError = 'Phone blocking is available in the Android build.';
    }
  }

  Future<void> _save() async {
    final data = <String, Object>{
      'until': _sessionEnd,
      'mins': _minutes,
      'goal': _goal,
      'strict': _strictMode,
      'blocked': _blocked.toList(),
      'limits': _dailyLimits,
      'history': _history,
      'tasks': _tasks.map((task) => task.toJson()).toList(),
    };
    await _prefs.setString('data', jsonEncode(data));
    await _syncNative();
    if (mounted) setState(() {});
  }

  Future<void> _onTick() async {
    if (!mounted || _sessionEnd == 0) return;
    if (_now >= _sessionEnd) {
      final completedMinutes = _minutes;
      final completedDay = _dayKey(DateTime.fromMillisecondsSinceEpoch(_sessionEnd));
      _history[completedDay] = (_history[completedDay] ?? 0) + completedMinutes;
      _sessionEnd = 0;
      await _save();
      if (_haptics) HapticFeedback.mediumImpact();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Session complete. $completedMinutes focused minutes added!'),
            backgroundColor: const Color(0xFF167B69),
          ),
        );
      }
    } else {
      setState(() {});
    }
  }

  Future<void> _startSession() async {
    if (_running) return;
    setState(() => _sessionEnd = _now + _minutes * 60000);
    await _save();
    if (_haptics) HapticFeedback.selectionClick();
    if (_blocked.isNotEmpty && !_permissionsGranted && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Timer started. Enable the two phone permissions to activate app blocking.'),
        ),
      );
    }
  }

  Future<void> _stopSession() async {
    if (_strictMode && _running) return;
    setState(() => _sessionEnd = 0);
    await _save();
    if (_haptics) HapticFeedback.selectionClick();
  }

  Future<void> _openPermissions() async {
    try {
      await _native.invokeMethod('grant');
    } on PlatformException catch (error) {
      _showMessage('Could not open Android settings: ${error.message ?? error.code}');
    } on MissingPluginException {
      _showMessage('Phone permissions are available in the Android build.');
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _setMinutes(int value) async {
    if (_running) return;
    setState(() => _minutes = value);
    await _save();
  }

  Future<void> _setBlocked(String packageName, bool value) async {
    if (_running && _strictMode) return;
    setState(() {
      if (value) {
        _blocked.add(packageName);
      } else {
        _blocked.remove(packageName);
      }
    });
    await _save();
  }

  Future<void> _setDailyLimit(String packageName, int minutes) async {
    if (_running && _strictMode) return;
    setState(() {
      if (minutes == 0) {
        _dailyLimits.remove(packageName);
      } else {
        _dailyLimits[packageName] = minutes;
      }
    });
    await _save();
  }

  Future<void> _addTask() async {
    final title = _taskController.text.trim();
    if (title.isEmpty) return;
    setState(() {
      _tasks.insert(0, FocusTask(title: title));
      _taskController.clear();
    });
    await _save();
  }

  Future<void> _toggleTask(FocusTask task, bool? value) async {
    setState(() => task.done = value ?? false);
    await _save();
  }

  Future<void> _deleteTask(FocusTask task) async {
    setState(() => _tasks.remove(task));
    await _save();
  }

  Future<void> _setGoal(double value) async {
    setState(() => _goal = value.round());
    await _save();
  }

  Future<void> _toggleHaptics(bool value) async {
    setState(() => _haptics = value);
    await _prefs.setBool('haptics', value);
  }

  String _formatTime(int seconds) {
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final remaining = seconds % 60;
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:'
          '${minutes.toString().padLeft(2, '0')}:'
          '${remaining.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:'
        '${remaining.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _focusPage(),
      _tasksPage(),
      _appsPage(),
      _progressPage(),
    ];

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Row(
          children: [
            Container(
              height: 34,
              width: 34,
              decoration: BoxDecoration(
                color: _accent.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Icon(Icons.anchor_rounded, color: _accent, size: 21),
            ),
            const SizedBox(width: 10),
            const Text('ANCHOR', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1.5, fontSize: 15)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: widget.darkMode ? 'Switch to light theme' : 'Switch to dark theme',
            onPressed: widget.onToggleTheme,
            icon: Icon(widget.darkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: KeyedSubtree(key: ValueKey(_tab), child: pages[_tab]),
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (value) => setState(() => _tab = value),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.timer_outlined), selectedIcon: Icon(Icons.timer_rounded), label: 'Focus'),
          NavigationDestination(icon: Icon(Icons.check_circle_outline_rounded), selectedIcon: Icon(Icons.check_circle_rounded), label: 'Tasks'),
          NavigationDestination(icon: Icon(Icons.shield_outlined), selectedIcon: Icon(Icons.shield_rounded), label: 'Apps'),
          NavigationDestination(icon: Icon(Icons.insights_outlined), selectedIcon: Icon(Icons.insights_rounded), label: 'Progress'),
        ],
      ),
    );
  }

  Widget _focusPage() {
    final left = _remainingSeconds;
    final totalSeconds = _minutes * 60;
    final progress = _running
        ? (1 - left / math.max(1, totalSeconds)).clamp(0.0, 1.0).toDouble()
        : 0.0;
    final pendingTasks = _tasks.where((task) => !task.done).length;

    return ListView(
      key: const PageStorageKey('focus-page'),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      children: [
        Text(
          _running ? 'STAY IN THE MOMENT' : 'MAKE TODAY COUNT',
          style: TextStyle(
            color: Theme.of(context).colorScheme.secondary,
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 2,
          ),
        ),
        const SizedBox(height: 7),
        Text(
          _running ? 'You’re doing great.' : 'A little focus goes a long way.',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.7),
        ),
        const SizedBox(height: 18),
        _timerCard(progress, left),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(child: _metricCard(Icons.bolt_rounded, '$_todayMinutes min', 'Focused today')),
            const SizedBox(width: 10),
            Expanded(child: _metricCard(Icons.local_fire_department_rounded, '$_streak days', 'Current streak')),
          ],
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(17),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(color: _accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(14)),
                  child: const Icon(Icons.checklist_rounded, color: _accent),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Your task list', style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 3),
                    Text('$pendingTasks tasks left to do', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).hintColor)),
                  ]),
                ),
                IconButton(onPressed: () => setState(() => _tab = 1), icon: const Icon(Icons.arrow_forward_rounded)),
              ],
            ),
          ),
        ),
        if (_nativeError != null) ...[
          const SizedBox(height: 12),
          _inlineNotice(_nativeError!, Icons.info_outline_rounded),
        ],
      ],
    );
  }

  Widget _timerCard(double progress, int left) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardText = Colors.white;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 21, 18, 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const [Color(0xFF123B43), Color(0xFF0D242F), Color(0xFF10202A)]
              : const [Color(0xFF167D71), Color(0xFF105B60)],
        ),
        boxShadow: [
          BoxShadow(color: const Color(0xFF0B8F7B).withValues(alpha: isDark ? 0.12 : 0.18), blurRadius: 28, offset: const Offset(0, 14)),
        ],
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(_running ? Icons.self_improvement_rounded : Icons.spa_rounded, color: _accent, size: 17),
              const SizedBox(width: 7),
              Text(_running ? 'FOCUS SESSION IN PROGRESS' : 'YOUR FOCUS TIMER', style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.45)),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 230,
            width: 230,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: progress,
                    strokeWidth: 9,
                    backgroundColor: Colors.white.withValues(alpha: 0.13),
                    valueColor: const AlwaysStoppedAnimation<Color>(_accent),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_running ? 'TIME REMAINING' : 'READY WHEN YOU ARE', style: const TextStyle(color: Colors.white60, fontSize: 9, fontWeight: FontWeight.w700, letterSpacing: 1.4)),
                    const SizedBox(height: 9),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _formatTime(left),
                        style: const TextStyle(color: Colors.white, fontSize: 54, fontWeight: FontWeight.w300, letterSpacing: -2.5, fontFeatures: [FontFeature.tabularFigures()]),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(_running ? 'One minute at a time.' : 'Choose a duration below', style: const TextStyle(color: Colors.white60, fontSize: 11)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 7,
            runSpacing: 7,
            children: [15, 25, 45, 60, 90].map((value) {
              final selected = value == _minutes;
              return ChoiceChip(
                label: Text('$value min'),
                selected: selected,
                showCheckmark: false,
                onSelected: _running ? null : (_) => _setMinutes(value),
                backgroundColor: Colors.white.withValues(alpha: 0.08),
                selectedColor: _accent,
                labelStyle: TextStyle(color: selected ? const Color(0xFF08231F) : cardText, fontSize: 11, fontWeight: FontWeight.w700),
                side: BorderSide(color: Colors.white.withValues(alpha: selected ? 0 : 0.12)),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              );
            }).toList(),
          ),
          const SizedBox(height: 17),
          SizedBox(
            width: double.infinity,
            height: 53,
            child: FilledButton.icon(
              onPressed: _running ? (_strictMode ? null : _stopSession) : _startSession,
              icon: Icon(_running ? Icons.stop_rounded : Icons.play_arrow_rounded, size: 22),
              label: Text(_running ? (_strictMode ? 'Strict mode is on' : 'End session') : 'Start focus session'),
              style: FilledButton.styleFrom(
                backgroundColor: _accent,
                foregroundColor: const Color(0xFF08231F),
                disabledBackgroundColor: _accent.withValues(alpha: 0.5),
                disabledForegroundColor: const Color(0xFF08231F).withValues(alpha: 0.7),
                textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
              ),
            ),
          ),
          const SizedBox(height: 7),
          Text('Your timer keeps its end time if you leave the app.', style: TextStyle(color: Colors.white.withValues(alpha: 0.55), fontSize: 10)),
        ],
      ),
    );
  }

  Widget _metricCard(IconData icon, String value, String label) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: _accent, size: 19),
          const SizedBox(height: 10),
          Text(value, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(label, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).hintColor)),
        ]),
      ),
    );
  }

  Widget _tasksPage() {
    final done = _tasks.where((task) => task.done).length;
    return ListView(
      key: const PageStorageKey('tasks-page'),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
      children: [
        _pageTitle('Small steps.', 'Turn your plans into finished tasks.'),
        const SizedBox(height: 18),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(17),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Expanded(child: Text('TODAY’S CHECKLIST', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.4))),
                Text('$done/${_tasks.length} done', style: TextStyle(color: Theme.of(context).colorScheme.secondary, fontWeight: FontWeight.w700, fontSize: 12)),
              ]),
              const SizedBox(height: 12),
              TextField(
                controller: _taskController,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _addTask(),
                decoration: InputDecoration(
                  hintText: 'Add something you want to finish',
                  prefixIcon: const Icon(Icons.add_rounded),
                  suffixIcon: IconButton(onPressed: _addTask, icon: const Icon(Icons.arrow_upward_rounded)),
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 13),
        if (_tasks.isEmpty)
          _emptyState(Icons.edit_note_rounded, 'No tasks yet', 'Add one small task and start there.')
        else
          ..._tasks.map((task) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: CheckboxListTile(
                    value: task.done,
                    onChanged: (value) => _toggleTask(task, value),
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(
                      task.title,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        decoration: task.done ? TextDecoration.lineThrough : null,
                        color: task.done ? Theme.of(context).hintColor : null,
                      ),
                    ),
                    secondary: IconButton(
                      tooltip: 'Delete task',
                      onPressed: () => _deleteTask(task),
                      icon: const Icon(Icons.close_rounded, size: 19),
                    ),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  ),
                ),
              )),
      ],
    );
  }

  Widget _appsPage() {
    final visibleApps = _apps.where((app) =>
        app['name']!.toLowerCase().contains(_appSearch.toLowerCase())).toList();
    final locked = _running && _strictMode;
    return ListView(
      key: const PageStorageKey('apps-page'),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
      children: [
        _pageTitle('Protect your focus.', 'Choose the apps that can wait until later.'),
        const SizedBox(height: 17),
        _permissionCard(),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Expanded(child: Text('APP CONTROLS', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.4))),
                Text('${_blocked.length} blocked', style: TextStyle(color: Theme.of(context).colorScheme.secondary, fontWeight: FontWeight.w700, fontSize: 12)),
              ]),
              const SizedBox(height: 12),
              TextField(
                controller: _appSearchController,
                decoration: const InputDecoration(hintText: 'Search installed apps', prefixIcon: Icon(Icons.search_rounded)),
                onChanged: (value) => setState(() => _appSearch = value),
              ),
              if (locked) ...[
                const SizedBox(height: 12),
                _inlineNotice('Strict mode is active. App-blocking settings are locked until this session ends.', Icons.lock_outline_rounded),
              ],
            ]),
          ),
        ),
        const SizedBox(height: 10),
        if (_apps.isEmpty)
          _emptyState(Icons.apps_rounded, 'App list unavailable', 'Open this screen again after installing the Android build.')
        else if (visibleApps.isEmpty)
          _emptyState(Icons.search_off_rounded, 'No matching apps', 'Try another app name.')
        else
          ...visibleApps.map(_appTile),
        const SizedBox(height: 12),
        _inlineNotice('Daily limits are counted approximately while the screen is on. Android may delay usage events, and some manufacturers restrict background services. Settings, your home screen, and your default dialer are excluded from blocking.', Icons.info_outline_rounded),
      ],
    );
  }

  Widget _permissionCard() {
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: _permissionsGranted
            ? const Color(0xFF0E6E5C).withValues(alpha: Theme.of(context).brightness == Brightness.dark ? 0.26 : 0.10)
            : Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(23),
        border: Border.all(color: _permissionsGranted ? _accent.withValues(alpha: 0.35) : Theme.of(context).dividerColor.withValues(alpha: 0.35)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(_permissionsGranted ? Icons.verified_user_rounded : Icons.shield_outlined, color: _permissionsGranted ? _accent : Theme.of(context).colorScheme.secondary),
          const SizedBox(width: 9),
          Expanded(child: Text(_permissionsGranted ? 'Phone protection is ready' : 'Two permissions needed', style: const TextStyle(fontWeight: FontWeight.w800))),
          if (_permissionsGranted) const Icon(Icons.check_circle_rounded, color: _accent, size: 20),
        ]),
        const SizedBox(height: 8),
        Text(
          _permissionsGranted
              ? 'Usage access detects which app is open. Display over other apps lets Anchor show the block screen. Core phone controls stay protected.'
              : 'To block selected apps, Android asks for Usage access and Display over other apps. Your timer and task list work without them. Settings, your home screen, and your default dialer are protected.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.45, color: Theme.of(context).hintColor),
        ),
        if (!_permissionsGranted) ...[
          const SizedBox(height: 13),
          SizedBox(
            width: double.infinity,
            child: FilledButton.tonalIcon(
              onPressed: _openPermissions,
              icon: const Icon(Icons.settings_rounded, size: 18),
              label: const Text('Review Android permissions'),
            ),
          ),
        ],
      ]),
    );
  }

  Widget _appTile(Map<String, String> app) {
    final id = app['id']!;
    final limit = _dailyLimits[id] ?? 0;
    final choices = [0, 15, 30, 60, 120];
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          child: Row(children: [
            Container(
              height: 42,
              width: 42,
              decoration: BoxDecoration(color: Theme.of(context).colorScheme.secondaryContainer, borderRadius: BorderRadius.circular(13)),
              child: Icon(Icons.apps_rounded, color: Theme.of(context).colorScheme.onSecondaryContainer),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(app['name']!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                DropdownButton<int>(
                  isDense: true,
                  value: choices.contains(limit) ? limit : 0,
                  underline: const SizedBox.shrink(),
                  icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).hintColor),
                  items: choices.map((value) => DropdownMenuItem(value: value, child: Text(value == 0 ? 'No daily limit' : '$value min / day'))).toList(),
                  onChanged: (_running && _strictMode) ? null : (value) {
                    if (value != null) _setDailyLimit(id, value);
                  },
                ),
              ]),
            ),
            Switch.adaptive(
              value: _blocked.contains(id),
              onChanged: (_running && _strictMode) ? null : (value) => _setBlocked(id, value),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _progressPage() {
    final total = _history.values.fold<int>(0, (sum, value) => sum + value);
    final lastSeven = List.generate(7, (index) => DateTime.now().subtract(Duration(days: 6 - index)));
    final maxValue = math.max(
      _goal,
      lastSeven
          .map((date) => _history[_dayKey(date)] ?? 0)
          .fold<int>(0, (a, b) => a > b ? a : b),
    );
    return ListView(
      key: const PageStorageKey('progress-page'),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
      children: [
        _pageTitle('Progress, not perfection.', 'Notice the time you are giving to what matters.'),
        const SizedBox(height: 18),
        Row(children: [
          Expanded(child: _metricCard(Icons.hourglass_bottom_rounded, '$total min', 'All-time focus')),
          const SizedBox(width: 10),
          Expanded(child: _metricCard(Icons.local_fire_department_rounded, '$_streak days', 'Current streak')),
        ]),
        const SizedBox(height: 13),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('LAST 7 DAYS', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.4)),
              const SizedBox(height: 18),
              SizedBox(
                height: 160,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: lastSeven.map((date) {
                    final minutes = _history[_dayKey(date)] ?? 0;
                    final fraction = (minutes / math.max(1, maxValue)).clamp(0.0, 1.0);
                    final isToday = _dayKey(date) == _dayKey(DateTime.now());
                    const labels = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                          Text('$minutes', style: TextStyle(fontSize: 9, color: Theme.of(context).hintColor, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 7),
                          Expanded(
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: FractionallySizedBox(
                                heightFactor: math.max(0.035, fraction).toDouble(),
                                child: Container(
                                  width: 19,
                                  decoration: BoxDecoration(
                                    color: isToday ? _accent : _accent.withValues(alpha: 0.35),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(labels[date.weekday - 1], style: TextStyle(fontSize: 10, color: isToday ? Theme.of(context).colorScheme.secondary : Theme.of(context).hintColor, fontWeight: isToday ? FontWeight.w800 : FontWeight.w500)),
                        ]),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 13),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Expanded(child: Text('DAILY FOCUS GOAL', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.4))),
                Text('$_goal min', style: const TextStyle(fontWeight: FontWeight.w800, color: _accent)),
              ]),
              const SizedBox(height: 8),
              Text('Today: $_todayMinutes of $_goal minutes', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).hintColor)),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: LinearProgressIndicator(value: (_todayMinutes / _goal).clamp(0.0, 1.0).toDouble(), minHeight: 9, backgroundColor: Theme.of(context).dividerColor.withValues(alpha: 0.25), color: _accent),
              ),
              Slider(
                min: 30,
                max: 360,
                divisions: 11,
                value: _goal.clamp(30, 360).toDouble(),
                label: '$_goal min',
                onChanged: (value) => setState(() => _goal = value.round()),
                onChangeEnd: _setGoal,
              ),
            ]),
          ),
        ),
        const SizedBox(height: 13),
        Card(
          child: Column(children: [
            SwitchListTile.adaptive(
              value: _strictMode,
              onChanged: _running ? null : (value) async {
                setState(() => _strictMode = value);
                await _save();
              },
              secondary: const Icon(Icons.lock_outline_rounded),
              title: const Text('Strict focus mode', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('Locks app-blocking controls and the stop button during a session.'),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            SwitchListTile.adaptive(
              value: _haptics,
              onChanged: _toggleHaptics,
              secondary: const Icon(Icons.vibration_rounded),
              title: const Text('Haptic feedback', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('A small vibration when a session starts or finishes.'),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            ListTile(
              leading: const Icon(Icons.privacy_tip_outlined),
              title: const Text('Privacy and permissions', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('See what Anchor can access on your phone.'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _showPrivacySheet,
            ),
          ]),
        ),
      ],
    );
  }

  void _showPrivacySheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Your privacy matters', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            const _PrivacyBullet(icon: Icons.phone_android_rounded, text: 'App names and focus settings are handled on your device.'),
            const _PrivacyBullet(icon: Icons.query_stats_rounded, text: 'Usage access is used to check which app is currently in the foreground and apply your limits.'),
            const _PrivacyBullet(icon: Icons.layers_outlined, text: 'Display over other apps is used only to show the block screen.'),
            const _PrivacyBullet(icon: Icons.cloud_off_rounded, text: 'This project does not include analytics, ads, or an internet permission.'),
            const SizedBox(height: 10),
            Text('Android controls these permissions. You can revoke them at any time in system settings. App blocking is a focus aid, not a tamper-proof security lock.', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).hintColor, height: 1.45)),
          ]),
        ),
      ),
    );
  }

  Widget _pageTitle(String title, String subtitle) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.6)),
          const SizedBox(height: 5),
          Text(subtitle, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).hintColor, height: 1.4)),
        ],
      );

  Widget _inlineNotice(String text, IconData icon) => Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(16)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18, color: Theme.of(context).colorScheme.secondary),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.4, color: Theme.of(context).hintColor))),
        ]),
      );

  Widget _emptyState(IconData icon, String title, String subtitle) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 38, horizontal: 20),
        child: Column(children: [
          Icon(icon, size: 38, color: Theme.of(context).colorScheme.secondary),
          const SizedBox(height: 10),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 5),
          Text(subtitle, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).hintColor)),
        ]),
      );
}

class _PrivacyBullet extends StatelessWidget {
  const _PrivacyBullet({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: Theme.of(context).colorScheme.secondary, size: 19),
          const SizedBox(width: 11),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.4))),
        ]),
      );
}
