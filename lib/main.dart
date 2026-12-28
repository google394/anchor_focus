import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

const native = MethodChannel('anchor');

void main() => runApp(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF12747A)),
      darkTheme: ThemeData(colorSchemeSeed: const Color(0xFF12747A), brightness: Brightness.dark),
      home: const Home(),
    ));

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  SharedPreferences? prefs;
  Map<String, dynamic> d = {
    'until': 0, 'mins': 25, 'strict': false, 'blocked': [],
    'limits': {}, 'history': {}, 'tasks': [],
  };
  List apps = [];
  bool allowed = false;
  int tab = 0;
  String search = '';
  Timer? timer;

  int get now => DateTime.now().millisecondsSinceEpoch;
  bool get running => d['until'] > 0;
  String day(DateTime t) => t.toIso8601String().substring(0, 10);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (prefs == null || !running) return;
      if (now >= d['until']) {
        final key = day(DateTime.fromMillisecondsSinceEpoch(d['until']));
        d['history'][key] = (d['history'][key] ?? 0) + d['mins'];
        d['until'] = 0;
        save();
      } else {
        setState(() {});
      }
    });
  }

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final saved = p.getString('data');
    if (saved != null) d = jsonDecode(saved);
    apps = await native.invokeMethod('apps');
    prefs = p;
    await refresh();
  }

  Future<void> refresh() async {
    allowed = await native.invokeMethod('allowed');
    await save();
  }

  Future<void> save() async {
    if (mounted) setState(() {});
    await prefs?.setString('data', jsonEncode(d));
    await native.invokeMethod('update', {
      'until': d['until'], 'blocked': d['blocked'], 'limits': d['limits'],
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed && prefs != null) refresh();
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Widget focus() {
    final left = running ? ((d['until'] - now) / 1000).ceil().clamp(0, 86400) : d['mins'] * 60;
    return ListView(padding: const EdgeInsets.all(20), children: [
      Center(
        child: Text('${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')}',
            style: const TextStyle(fontSize: 76, fontWeight: FontWeight.w200)),
      ),
      Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
        for (final m in [15, 25, 45, 60, 90])
          ChoiceChip(
            label: Text('$m min'),
            selected: d['mins'] == m,
            onSelected: running ? null : (_) { d['mins'] = m; save(); },
          ),
      ]),
      SwitchListTile(
        title: const Text('Strict mode'),
        subtitle: const Text('No stopping or unblocking during a session'),
        value: d['strict'],
        onChanged: running ? null : (v) { d['strict'] = v; save(); },
      ),
      FilledButton(
        onPressed: running && d['strict']
            ? null
            : () { d['until'] = running ? 0 : now + d['mins'] * 60000; save(); },
        child: Text(running ? 'Stop session' : 'Start focusing'),
      ),
      const SizedBox(height: 24),
      TextField(
        key: ValueKey(d['tasks'].length),
        decoration: const InputDecoration(labelText: 'Add a task, then press enter'),
        onSubmitted: (t) {
          if (t.trim().isEmpty) return;
          d['tasks'].add({'t': t.trim(), 'done': false});
          save();
        },
      ),
      for (final task in d['tasks'])
        CheckboxListTile(
          title: Text(task['t']),
          value: task['done'],
          onChanged: (v) { task['done'] = v; save(); },
          secondary: IconButton(
            icon: const Icon(Icons.close),
            onPressed: () { d['tasks'].remove(task); save(); },
          ),
        ),
    ]);
  }

  Widget blocker() {
    final locked = running && d['strict'];
    final shown = apps.where((a) => a['name'].toLowerCase().contains(search.toLowerCase())).toList();
    return Column(children: [
      if (!allowed)
        ListTile(
          title: const Text('Blocking needs two permissions'),
          trailing: FilledButton(onPressed: () => native.invokeMethod('grant'), child: const Text('Allow')),
        ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: TextField(
          decoration: const InputDecoration(labelText: 'Search apps'),
          onChanged: (v) => setState(() => search = v),
        ),
      ),
      Expanded(
        child: ListView.builder(
          itemCount: shown.length,
          itemBuilder: (_, i) {
            final String id = shown[i]['id'];
            return ListTile(
              title: Text(shown[i]['name']),
              subtitle: DropdownButton<int>(
                value: d['limits'][id] ?? 0,
                items: [
                  for (final m in [0, 15, 30, 60, 120])
                    DropdownMenuItem(value: m, child: Text(m == 0 ? 'No daily limit' : '$m min a day')),
                ],
                onChanged: locked
                    ? null
                    : (m) { m == 0 ? d['limits'].remove(id) : d['limits'][id] = m; save(); },
              ),
              trailing: Switch(
                value: d['blocked'].contains(id),
                onChanged: locked
                    ? null
                    : (v) { v ? d['blocked'].add(id) : d['blocked'].remove(id); save(); },
              ),
            );
          },
        ),
      ),
    ]);
  }

  Widget progress() {
    final today = DateTime.now();
    int at(int ago) => d['history'][day(DateTime(today.year, today.month, today.day - ago))] ?? 0;
    var streak = 0;
    for (var i = at(0) > 0 ? 0 : 1; at(i) > 0; i++) {
      streak++;
    }
    final total = d['history'].values.fold(0, (a, b) => a + b);
    return ListView(padding: const EdgeInsets.all(20), children: [
      Text('$streak day streak', style: Theme.of(context).textTheme.headlineMedium),
      Text('$total minutes focused in all'),
      const SizedBox(height: 24),
      for (var i = 0; i < 7; i++)
        ListTile(
          title: Text(i == 0 ? 'Today' : day(DateTime(today.year, today.month, today.day - i))),
          subtitle: LinearProgressIndicator(value: (at(i) / 120).clamp(0.0, 1.0)),
          trailing: Text('${at(i)} min'),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Anchor Focus')),
        body: prefs == null
            ? const Center(child: CircularProgressIndicator())
            : [focus, blocker, progress][tab](),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (i) => setState(() => tab = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.timer), label: 'Focus'),
            NavigationDestination(icon: Icon(Icons.block), label: 'Apps'),
            NavigationDestination(icon: Icon(Icons.bar_chart), label: 'Progress'),
          ],
        ),
      );
}
