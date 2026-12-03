import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'data.dart';
import 'notify.dart';
import 'widgets.dart';

const _always = AlwaysScrollableScrollPhysics();

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});
  @override
  ConsumerState<HomePage> createState() => _HomeS();
}

class _HomeS extends ConsumerState<HomePage> {
  int? sel;
  @override
  Widget build(BuildContext context) {
    final tv = ref.watch(teamsP);
    if (tv.hasError) return Err(msg(tv.error!), () => ref.invalidate(teamsP));
    if (!tv.hasValue) return const SkList();
    final teams = tv.value!;
    final now = DateTime.now();
    final td = dayP(ymd(now)), tm = dayP(ymd(now.add(const Duration(days: 1))));
    bool ok(Fx f) => sel == null || f.h['id'] == sel || f.a['id'] == sel;
    final live = (ref.watch(liveP).valueOrNull ?? []).where(ok).toList();
    final liveIds = live.map((e) => e.id).toSet();
    Widget sec(String t, ProviderListenable<AsyncValue<List<Fx>>> p, ProviderBase<Object?> inv, {Set<int> skip = const {}}) => ref.watch(p).when(
        loading: () => const SkList(),
        error: (e, _) => Err(msg(e), () => ref.invalidate(inv)),
        data: (l) {
          final x = l.where((f) => ok(f) && !skip.contains(f.id)).toList();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Head(t), if (x.isEmpty) const Empty('لا توجد مباريات') else ...x.map((f) => MatchCard(f))]);
        });
    Widget chip(String l, int? id) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: ChoiceChip(label: Text(l, style: TextStyle(color: sel == id ? Colors.white : null)), selected: sel == id, selectedColor: red, showCheckmark: false, onSelected: (_) => setState(() => sel = id)));
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(liveP);
        ref.invalidate(td);
        ref.invalidate(tm);
        try {
          await ref.read(td.future);
        } catch (_) {}
      },
      child: ListView(physics: _always, children: [
        SizedBox(height: 52, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.all(8), children: [chip('الكل', null), for (final t in teams) chip(t.label, t.id)])),
        if (live.isNotEmpty) ...[const Head('مباشر الآن', live: true), ...live.map((f) => MatchCard(f))],
        sec('اليوم', td, td, skip: liveIds),
        sec('غدًا', tm, tm),
        const SizedBox(height: 24),
      ]),
    );
  }
}

class MatchesPage extends ConsumerStatefulWidget {
  const MatchesPage({super.key});
  @override
  ConsumerState<MatchesPage> createState() => _MatchesS();
}

class _MatchesS extends ConsumerState<MatchesPage> {
  DateTime d = DateTime.now();
  String q = '';
  @override
  Widget build(BuildContext context) {
    const wd = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
    final p = dayP(ymd(d));
    final days = [for (var i = -3; i < 11; i++) DateTime.now().add(Duration(days: i))];
    return Column(children: [
      SizedBox(
          height: 60,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.all(8), children: [
            IconButton(
                icon: const Icon(Icons.edit_calendar),
                onPressed: () async {
                  final r = await showDatePicker(context: context, initialDate: d, firstDate: DateTime(2000), lastDate: DateTime(2100));
                  if (r != null) setState(() => d = r);
                }),
            for (final x in days)
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: ChoiceChip(
                      label: Text('${wd[ma(x).weekday - 1]} ${ma(x).day}', style: TextStyle(color: ymd(x) == ymd(d) ? Colors.white : null)),
                      selected: ymd(x) == ymd(d),
                      selectedColor: green,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => d = x))),
          ])),
      Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(onChanged: (v) => setState(() => q = v.trim().toLowerCase()), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'ابحث بالبطولة أو المنتخب', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))), isDense: true))),
      Expanded(
          child: RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(p);
                try {
                  await ref.read(p.future);
                } catch (_) {}
              },
              child: ListView(physics: _always, children: [
                view<List<Fx>>(ref.watch(p), () => ref.invalidate(p), (l) {
                  final x = l.where((f) => q.isEmpty || '${f.league} ${f.h['name']} ${f.a['name']}'.toLowerCase().contains(q)).toList();
                  return x.isEmpty ? const Empty('لا توجد مباريات في هذا اليوم') : Column(children: x.map((f) => MatchCard(f)).toList());
                })
              ]))),
    ]);
  }
}

class TeamsPage extends ConsumerWidget {
  const TeamsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fav = ref.watch(favP);
    return RefreshIndicator(
        onRefresh: () async => ref.invalidate(teamsP),
        child: ListView(physics: _always, children: [
          view<List<Team>>(ref.watch(teamsP), () => ref.invalidate(teamsP), (l) => l.isEmpty
              ? const Empty('لم يتم العثور على منتخبات')
              : Column(children: [
                  for (final t in l)
                    ListTile(
                        leading: Logo(t.logo, s: 36),
                        title: Text(t.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(t.name),
                        trailing: Icon(fav.contains('t:${t.id}') ? Icons.star : Icons.chevron_left, color: fav.contains('t:${t.id}') ? Colors.amber : null),
                        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TeamPage(t)))),
                ]))
        ]));
  }
}

class TeamPage extends ConsumerWidget {
  const TeamPage(this.t, {super.key});
  final Team t;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fav = ref.watch(favP).contains('t:${t.id}');
    const pos = {'Goalkeeper': 'حراس المرمى', 'Defender': 'المدافعون', 'Midfielder': 'لاعبو الوسط', 'Attacker': 'المهاجمون'};
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(title: Text(t.label), actions: [IconButton(icon: Icon(fav ? Icons.star : Icons.star_border), onPressed: () => ref.read(favP.notifier).toggle('t:${t.id}'))], bottom: const TabBar(tabs: [Tab(text: 'المباريات'), Tab(text: 'اللاعبون')])),
        body: TabBarView(children: [
          ListView(physics: _always, children: [
            view<List<Fx>>(ref.watch(teamFxP(t.id)), () => ref.invalidate(teamFxP(t.id)), (l) => l.isEmpty ? const Empty('لا توجد مباريات') : Column(children: l.reversed.map((f) => MatchCard(f)).toList()))
          ]),
          ListView(physics: _always, children: [
            view<Map>(ref.watch(squadP(t.id)), () => ref.invalidate(squadP(t.id)), (m) {
              final pl = (m['players'] as List).cast<Map>();
              if (pl.isEmpty) return const Empty('لم تُنشر قائمة اللاعبين بعد');
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (m['coach'] != null) ListTile(leading: const Icon(Icons.sports), title: Text('${m['coach']}'), subtitle: const Text('المدرب')),
                for (final e in pos.entries) ...[
                  if (pl.any((p) => p['position'] == e.key)) Head(e.value),
                  for (final p in pl.where((p) => p['position'] == e.key)) ListTile(dense: true, leading: CircleAvatar(child: Text('${p['number'] ?? '-'}')), title: Text('${p['name']}'), subtitle: Text('العمر ${p['age'] ?? '-'}')),
                ],
              ]);
            })
          ]),
        ]),
      ),
    );
  }
}

class AlertsPage extends ConsumerWidget {
  const AlertsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(subTeamsP), se = ref.watch(subEvP);
    final teams = ref.watch(teamsP).valueOrNull ?? [];
    return ListView(children: [
      if (!fbReady)
        Container(margin: const EdgeInsets.all(16), padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: Colors.amber.withOpacity(.2), borderRadius: BorderRadius.circular(12)), child: const Text('الإشعارات غير مفعّلة: إعدادات Firebase غير مضبوطة في هذا البناء.')),
      const Head('الفئات'),
      if (teams.isNotEmpty)
        SwitchListTile(
            title: const Text('تفعيل كل الفئات'),
            value: teams.every((t) => st.contains('${t.id}')),
            onChanged: (on) {
              ref.read(subTeamsP.notifier).put(on ? teams.map((t) => '${t.id}').toSet() : <String>{});
              for (final t in teams) {
                setTopic('team_${t.id}', on);
              }
            }),
      for (final t in teams)
        SwitchListTile(
            title: Text(t.label),
            value: st.contains('${t.id}'),
            onChanged: (on) {
              ref.read(subTeamsP.notifier).toggle('${t.id}');
              setTopic('team_${t.id}', on);
            }),
      const Head('نوع التنبيه'),
      for (final e in evs.entries)
        SwitchListTile(
            title: Text(e.value),
            value: se.contains(e.key),
            onChanged: (on) {
              ref.read(subEvP.notifier).toggle(e.key);
              setTopic('ev_${e.key}', on);
            }),
      const SizedBox(height: 24),
    ]);
  }
}

class FavoritesPage extends ConsumerWidget {
  const FavoritesPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fav = ref.watch(favP);
    final teams = (ref.watch(teamsP).valueOrNull ?? []).where((t) => fav.contains('t:${t.id}')).toList();
    return RefreshIndicator(
        onRefresh: () async => ref.invalidate(favFxP),
        child: ListView(physics: _always, children: [
          if (teams.isNotEmpty) const Head('المنتخبات'),
          for (final t in teams) ListTile(leading: Logo(t.logo, s: 36), title: Text(t.label), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TeamPage(t)))),
          const Head('المباريات'),
          view<List<Fx>>(ref.watch(favFxP), () => ref.invalidate(favFxP), (l) => l.isEmpty ? const Empty('أضف مباريات بالضغط على ⭐') : Column(children: l.map((f) => MatchCard(f)).toList())),
        ]));
  }
}
