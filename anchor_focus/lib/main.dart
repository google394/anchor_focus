import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

const channel = MethodChannel('anchor/block');
const apps = {
  'Instagram': 'com.instagram.android',
  'YouTube': 'com.google.android.youtube',
  'Facebook': 'com.facebook.katana',
  'Snapchat': 'com.snapchat.android',
  'X (Twitter)': 'com.twitter.android',
  'Reddit': 'com.reddit.frontpage',
};

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(MaterialApp(
    title: 'Anchor Focus',
    theme: ThemeData(colorSchemeSeed: const Color(0xFF1F5F8B)),
    darkTheme: ThemeData(
        colorSchemeSeed: const Color(0xFF1F5F8B), brightness: Brightness.dark),
    home: Home(prefs),
  ));
}

class Home extends StatefulWidget {
  const Home(this.prefs, {super.key});
  final SharedPreferences prefs;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  late final p = widget.prefs;
  late final tasks = p.getStringList('tasks') ?? <String>[];
  late final blocked = (p.getStringList('blocked') ?? <String>[]).toSet();
  late final log = Map<String, int>.from(jsonDecode(p.getString('log') ?? '{}'));
  late int minutes = p.getInt('minutes') ?? 25;
  late int goal = p.getInt('goal') ?? 120;
  int tab = 0;
  Timer? ticker;
  final input = TextEditingController();

  int get end => p.getInt('end') ?? 0;
  int get now => DateTime.now().millisecondsSinceEpoch;
  String day(int ago) {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day - ago).toString().substring(0, 10);
  }

  int get streak {
    var i = (log[day(0)] ?? 0) > 0 ? 0 : 1;
    var s = 0;
    while ((log[day(i)] ?? 0) > 0) {
      s++;
      i++;
    }
    return s;
  }

  @override
  void initState() {
    super.initState();
    ticker = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  @override
  void dispose() {
    ticker?.cancel();
    input.dispose();
    super.dispose();
  }

  void tick() {
    if (end > 0 && now >= end) {
      log[day(0)] = (log[day(0)] ?? 0) + (p.getInt('running') ?? 0);
      p.setString('log', jsonEncode(log));
      p.remove('end');
      HapticFeedback.vibrate();
    }
    setState(() {});
  }

  Future<void> start() async {
    final until = now + minutes * 60000;
    await p.setInt('running', minutes);
    await p.setInt('end', until);
    await channel.invokeMethod(
        'block', {'apps': blocked.toList(), 'until': until});
    setState(() {});
  }

  Future<void> stop() async {
    await p.remove('end');
    await channel.invokeMethod('block', {'apps': <String>[], 'until': 0});
    setState(() {});
  }

  Widget focus() {
    final running = end > now;
    final left = running ? (end - now) ~/ 1000 : minutes * 60;
    final today = log[day(0)] ?? 0;
    return ListView(padding: const EdgeInsets.all(24), children: [
      Text(
        '${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')}',
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 80, fontWeight: FontWeight.w200),
      ),
      Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
        for (final m in [15, 25, 45, 60, 90])
          ChoiceChip(
            label: Text('$m min'),
            selected: m == minutes,
            onSelected: running
                ? null
                : (_) => setState(() {
                      minutes = m;
                      p.setInt('minutes', m);
                    }),
          ),
      ]),
      const SizedBox(height: 16),
      FilledButton(
          onPressed: running ? stop : start,
          child: Text(running ? 'Give up' : 'Start focusing')),
      const SizedBox(height: 32),
      Text('Today: $today of $goal min. Streak: $streak days.'),
      const SizedBox(height: 8),
      LinearProgressIndicator(value: (today / goal).clamp(0.0, 1.0)),
      Slider(
        min: 30,
        max: 480,
        divisions: 15,
        value: goal.toDouble(),
        label: '$goal min daily goal',
        onChanged: (v) => setState(() {
          goal = v.round();
          p.setInt('goal', goal);
        }),
      ),
    ]);
  }

  void saveTasks() => setState(() => p.setStringList('tasks', tasks));

  Widget todo() => ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
          controller: input,
          decoration: const InputDecoration(labelText: 'Add a task'),
          onSubmitted: (t) {
            if (t.trim().isEmpty) return;
            tasks.add(t.trim());
            input.clear();
            saveTasks();
          },
        ),
        for (var i = 0; i < tasks.length; i++)
          CheckboxListTile(
            value: false,
            title: Text(tasks[i]),
            onChanged: (_) {
              tasks.removeAt(i);
              saveTasks();
            },
          ),
      ]);

  Widget blocker() => ListView(children: [
        ListTile(
          title: const Text('Turn on blocking permission'),
          subtitle: const Text(
              'Enable Anchor Focus in Accessibility settings. It only checks which app is open.'),
          trailing: const Icon(Icons.open_in_new),
          onTap: () => channel.invokeMethod('settings'),
        ),
        for (final a in apps.entries)
          SwitchListTile(
            title: Text(a.key),
            value: blocked.contains(a.value),
            onChanged: end > now
                ? null
                : (on) => setState(() {
                      on ? blocked.add(a.value) : blocked.remove(a.value);
                      p.setStringList('blocked', blocked.toList());
                    }),
          ),
      ]);

  Widget stats() => ListView(padding: const EdgeInsets.all(24), children: [
        Text('Last 7 days', style: Theme.of(context).textTheme.titleLarge),
        for (var i = 0; i < 7; i++)
          ListTile(
            title: Text(day(i)),
            trailing: Text('${log[day(i)] ?? 0} min'),
            subtitle: LinearProgressIndicator(
                value: ((log[day(i)] ?? 0) / goal).clamp(0.0, 1.0)),
          ),
      ]);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Anchor Focus')),
        body: [focus, todo, blocker, stats][tab](),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (i) => setState(() => tab = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.timer), label: 'Focus'),
            NavigationDestination(icon: Icon(Icons.checklist), label: 'Tasks'),
            NavigationDestination(icon: Icon(Icons.block), label: 'Block'),
            NavigationDestination(icon: Icon(Icons.bar_chart), label: 'Stats'),
          ],
        ),
      );
}
