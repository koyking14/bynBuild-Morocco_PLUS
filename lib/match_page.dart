import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'data.dart';
import 'widgets.dart';

class MatchPage extends ConsumerWidget {
  const MatchPage(this.id, {super.key});
  final int id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fav = ref.watch(favP).contains('m:$id');
    return Scaffold(
      appBar: AppBar(title: const Text('تفاصيل المباراة'), actions: [IconButton(icon: Icon(fav ? Icons.star : Icons.star_border), onPressed: () => ref.read(favP.notifier).toggle('m:$id'))]),
      body: view<Fx>(ref.watch(detailP(id)), () => ref.invalidate(detailP(id)), (f) => _Body(f)),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body(this.f);
  final Fx f;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
      length: 4,
      child: Column(children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
          decoration: const BoxDecoration(gradient: LinearGradient(colors: [red, Color(0xFF7A1216)])),
          child: Column(children: [
            Text('${f.league} · ${f.round}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [teamCol(f.h, c: Colors.white, s: 54), scoreBox(f, c: Colors.white, sz: 34), teamCol(f.a, c: Colors.white, s: 54)]),
          ]),
        ),
        const TabBar(tabs: [Tab(text: 'الأحداث'), Tab(text: 'التشكيلة'), Tab(text: 'الإحصائيات'), Tab(text: 'معلومات')]),
        Expanded(child: TabBarView(children: [_events(context), _Lineup(f), _stats(context), _info(context, ref)])),
      ]),
    );
  }

  Widget _events(BuildContext context) {
    final ev = f.events.reversed.toList();
    if (ev.isEmpty) return const Empty('لا توجد أحداث بعد');
    const det = {'Own Goal': 'هدف عكسي', 'Penalty': 'ركلة جزاء', 'Missed Penalty': 'ركلة جزاء ضائعة'};
    return ListView(padding: const EdgeInsets.all(12), children: [
      for (final e in ev)
        Builder(builder: (_) {
          final home = e['team']['id'] == f.h['id'];
          final t = '${e['type']}', d = '${e['detail']}';
          final (ic, col) = switch (t) {
            'Goal' => (Icons.sports_soccer, Colors.green),
            'Card' => (Icons.rectangle, d.contains('Red') || d.contains('Second') ? Colors.red : Colors.amber),
            'subst' => (Icons.swap_horiz, Colors.blue),
            'Var' => (Icons.videocam, Colors.purple),
            _ => (Icons.info_outline, Colors.grey),
          };
          final pn = '${e['player']?['name'] ?? ''}', an = e['assist']?['name'];
          final sub = t == 'subst' ? 'دخل: $an' : (det[d] ?? (t == 'Var' ? d : (an != null ? 'تمريرة: $an' : '')));
          final extra = e['time']['extra'];
          final content = Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(ic, color: col, size: 20),
            const SizedBox(width: 6),
            Flexible(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(pn, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)), if (sub.isNotEmpty) Text(sub, style: const TextStyle(fontSize: 11, color: Colors.grey))])),
          ]);
          return Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                Expanded(child: home ? Align(alignment: AlignmentDirectional.centerEnd, child: content) : const SizedBox()),
                Container(width: 54, alignment: Alignment.center, child: Text("${e['time']['elapsed']}${extra != null ? '+$extra' : ''}'", style: const TextStyle(fontWeight: FontWeight.w800))),
                Expanded(child: home ? const SizedBox() : Align(alignment: AlignmentDirectional.centerStart, child: content)),
              ]));
        }),
    ]);
  }

  Widget _stats(BuildContext context) {
    if (f.stats.length < 2) return const Empty('الإحصائيات غير متوفرة بعد');
    const lb = {'Ball Possession': 'الاستحواذ', 'Total Shots': 'التسديدات', 'Shots on Goal': 'على المرمى', 'Corner Kicks': 'الركنيات', 'Fouls': 'الأخطاء', 'Yellow Cards': 'البطاقات الصفراء', 'Red Cards': 'البطاقات الحمراء', 'Total passes': 'التمريرات', 'Offsides': 'التسلل', 'Goalkeeper Saves': 'التصديات'};
    final hs = f.stats.firstWhere((s) => s['team']['id'] == f.h['id'], orElse: () => f.stats[0])['statistics'] as List;
    final as_ = f.stats.firstWhere((s) => s['team']['id'] == f.a['id'], orElse: () => f.stats[1])['statistics'] as List;
    double n(dynamic v) => double.tryParse('$v'.replaceAll('%', '')) ?? 0;
    return ListView(padding: const EdgeInsets.all(16), children: [
      for (final s in hs)
        if (lb.containsKey(s['type']))
          Builder(builder: (_) {
            final av = as_.firstWhere((x) => x['type'] == s['type'], orElse: () => {'value': 0})['value'];
            final a = n(s['value']), b = n(av);
            final tot = a + b;
            return Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(children: [
                  Row(children: [Text('${s['value'] ?? 0}', style: const TextStyle(fontWeight: FontWeight.w800)), Expanded(child: Text(lb[s['type']]!, textAlign: TextAlign.center)), Text('${av ?? 0}', style: const TextStyle(fontWeight: FontWeight.w800))]),
                  const SizedBox(height: 4),
                  ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Row(children: [
                        Expanded(flex: tot == 0 ? 1 : (a * 100).round() + 1, child: Container(height: 8, color: red)),
                        const SizedBox(width: 2),
                        Expanded(flex: tot == 0 ? 1 : (b * 100).round() + 1, child: Container(height: 8, color: green)),
                      ])),
                ]));
          }),
    ]);
  }

  Widget _info(BuildContext context, WidgetRef ref) {
    Widget row(IconData i, String k, String v) => ListTile(dense: true, leading: Icon(i), title: Text(k), trailing: Text(v, style: const TextStyle(fontWeight: FontWeight.w700)));
    final h2h = ref.watch(h2hP('${f.h['id']}-${f.a['id']}'));
    return ListView(children: [
      row(Icons.emoji_events, 'البطولة', f.league),
      row(Icons.format_list_numbered, 'الجولة', f.round),
      row(Icons.stadium, 'الملعب', f.venue),
      row(Icons.location_city, 'المدينة', f.city),
      row(Icons.sports, 'الحكم', f.referee),
      row(Icons.schedule, 'الموعد بتوقيت المغرب', '${hm(f.time)}  ${dmy(f.time)}'),
      const Head('المواجهات السابقة'),
      h2h.when(
          loading: () => const Sk(h: 60),
          error: (e, _) => Err(msg(e), () => ref.invalidate(h2hP('${f.h['id']}-${f.a['id']}'))),
          data: (l) => l.isEmpty
              ? const Empty('لا توجد مواجهات سابقة')
              : Column(children: [
                  for (final x in l.reversed)
                    ListTile(dense: true, title: Text('${x.h['name']}  ${x.hg ?? '-'} - ${x.ag ?? '-'}  ${x.a['name']}', textAlign: TextAlign.center), subtitle: Text('${dmy(x.time)} · ${x.league}', textAlign: TextAlign.center)),
                ])),
    ]);
  }
}

class _Lineup extends StatefulWidget {
  const _Lineup(this.f);
  final Fx f;
  @override
  State<_Lineup> createState() => _LineupS();
}

class _LineupS extends State<_Lineup> {
  int i = 0;
  @override
  Widget build(BuildContext context) {
    final l = widget.f.lineups;
    if (l.isEmpty) return const Empty('التشكيلة الرسمية لم تُعلن بعد');
    final lu = l[min(i, l.length - 1)] as Map;
    final xi = [for (final e in lu['startXI'] as List) Map.of(e['player'] as Map)];
    final rows = <int, List<Map>>{};
    for (final p in xi) {
      final g = '${p['grid']}'.split(':');
      if (g.length == 2) rows.putIfAbsent(int.parse(g[0]), () => []).add({...p, 'c': int.parse(g[1])});
    }
    final nr = rows.isEmpty ? 1 : rows.keys.reduce(max);
    const pos = {'G': 'حارس مرمى', 'D': 'مدافع', 'M': 'وسط', 'F': 'مهاجم'};
    return ListView(padding: const EdgeInsets.all(12), children: [
      Wrap(spacing: 8, children: [
        for (var k = 0; k < l.length; k++) ChoiceChip(label: Text('${l[k]['team']['name']}', style: TextStyle(color: i == k ? Colors.white : null)), selected: i == k, selectedColor: red, showCheckmark: false, onSelected: (_) => setState(() => i = k)),
      ]),
      const SizedBox(height: 8),
      Text('التشكيلة: ${lu['formation'] ?? '-'}  ·  المدرب: ${lu['coach']?['name'] ?? '-'}', style: const TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      AspectRatio(
        aspectRatio: .75,
        child: LayoutBuilder(builder: (ctx, k) {
          final marks = <Widget>[];
          rows.forEach((r, ps) {
            ps.sort((a, b) => (a['c'] as int).compareTo(b['c'] as int));
            for (var x = 0; x < ps.length; x++) {
              final p = ps[x];
              final name = '${p['name']}'.split(' ').last;
              marks.add(Positioned(
                left: (x + 1) / (ps.length + 1) * k.maxWidth - 32,
                top: (1 - (r - .5) / nr) * k.maxHeight - 26,
                width: 64,
                child: GestureDetector(
                  onTap: () => showModalBottomSheet(context: ctx, builder: (_) => Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [Text('#${p['number']}  ${p['name']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)), const SizedBox(height: 6), Text(pos[p['pos']] ?? '${p['pos']}')]))),
                  child: Column(children: [
                    CircleAvatar(radius: 15, backgroundColor: Colors.white, child: Text('${p['number']}', style: const TextStyle(color: red, fontWeight: FontWeight.w800, fontSize: 12))),
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ));
            }
          });
          return Stack(children: [
            Positioned.fill(child: Container(decoration: BoxDecoration(color: const Color(0xFF1B7F4B), borderRadius: BorderRadius.circular(16)))),
            Positioned.fill(child: CustomPaint(painter: _Pitch())),
            ...marks,
          ]);
        }),
      ),
      const Head('البدلاء'),
      Wrap(spacing: 6, runSpacing: 6, children: [for (final s in lu['substitutes'] as List) Chip(label: Text('${s['player']['number']} ${s['player']['name']}', style: const TextStyle(fontSize: 12)))]),
    ]);
  }
}

class _Pitch extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()
      ..color = Colors.white54
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    c.drawRect(Rect.fromLTWH(8, 8, s.width - 16, s.height - 16), p);
    c.drawLine(Offset(8, s.height / 2), Offset(s.width - 8, s.height / 2), p);
    c.drawCircle(Offset(s.width / 2, s.height / 2), s.width * .12, p);
    final bw = s.width * .5, bh = s.height * .14;
    c.drawRect(Rect.fromLTWH((s.width - bw) / 2, 8, bw, bh), p);
    c.drawRect(Rect.fromLTWH((s.width - bw) / 2, s.height - 8 - bh, bw, bh), p);
  }

  @override
  bool shouldRepaint(_) => false;
}
