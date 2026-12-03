import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'data.dart';
import 'match_page.dart';

const red = Color(0xFFC1272D), green = Color(0xFF006233);

class Sk extends StatefulWidget {
  const Sk({super.key, this.h = 100});
  final double h;
  @override
  State<Sk> createState() => _SkS();
}

class _SkS extends State<Sk> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
      opacity: Tween<double>(begin: .35, end: .9).animate(c),
      child: Container(height: widget.h, margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6), decoration: BoxDecoration(color: Theme.of(context).colorScheme.onSurface.withOpacity(.12), borderRadius: BorderRadius.circular(18))));
}

class SkList extends StatelessWidget {
  const SkList({super.key});
  @override
  Widget build(BuildContext context) => Column(children: [for (var i = 0; i < 4; i++) const Sk()]);
}

class Err extends StatelessWidget {
  const Err(this.m, this.retry, {super.key});
  final String m;
  final VoidCallback retry;
  bool get _key => m == kNoKey || m.startsWith('رفض المزود');

  Future<void> _ask(BuildContext c) async {
    final ctl = TextEditingController();
    final k = await showDialog<String>(
        context: c,
        builder: (d) => AlertDialog(
              title: const Text('مفتاح API-Football'),
              content: TextField(controller: ctl, textDirection: TextDirection.ltr, decoration: const InputDecoration(hintText: 'الصق المفتاح هنا')),
              actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(d, ctl.text), child: const Text('حفظ'))],
            ));
    if (k == null || k.trim().isEmpty || !c.mounted) return;
    await saveKey(k);
    if (!c.mounted) return;
    final cn = ProviderScope.containerOf(c);
    cn.invalidate(teamsP);
    cn.invalidate(liveP);
    cn.invalidate(dayP);
    cn.invalidate(teamFxP);
    cn.invalidate(squadP);
    cn.invalidate(favFxP);
    cn.invalidate(detailP);
    cn.invalidate(h2hP);
    retry();
  }

  @override
  Widget build(BuildContext context) => Center(
      child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.wifi_off_rounded, size: 48),
            const SizedBox(height: 12),
            Text(m, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            if (_key) ...[FilledButton(onPressed: () => _ask(context), child: const Text('إدخال مفتاح API-Football')), const SizedBox(height: 8)],
            FilledButton.tonal(onPressed: retry, child: const Text('إعادة المحاولة')),
          ])));
}

class Empty extends StatelessWidget {
  const Empty(this.t, {super.key});
  final String t;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(t, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))));
}

class Head extends StatelessWidget {
  const Head(this.t, {super.key, this.live = false});
  final String t;
  final bool live;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
      child: Row(children: [
        if (live) const Padding(padding: EdgeInsetsDirectional.only(end: 6), child: Icon(Icons.circle, color: red, size: 10)),
        Text(t, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
      ]));
}

class Logo extends StatelessWidget {
  const Logo(this.url, {super.key, this.s = 44});
  final String? url;
  final double s;
  @override
  Widget build(BuildContext context) => url == null || url!.isEmpty
      ? Icon(Icons.shield_outlined, size: s)
      : Image.network(url!, width: s, height: s, errorBuilder: (_, __, ___) => Icon(Icons.shield_outlined, size: s));
}

Widget view<T>(AsyncValue<T> v, VoidCallback retry, Widget Function(T) ok) => v.when(loading: () => const SkList(), error: (e, _) => Err(msg(e), retry), data: ok);

class Countdown extends StatefulWidget {
  const Countdown(this.t, {super.key, this.color});
  final DateTime t;
  final Color? color;
  @override
  State<Countdown> createState() => _CdS();
}

class _CdS extends State<Countdown> {
  Timer? tm;
  @override
  void initState() {
    super.initState();
    tm = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    tm?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.t.difference(DateTime.now());
    final s = TextStyle(color: widget.color ?? green, fontSize: 12, fontWeight: FontWeight.w700);
    if (d.isNegative) return Text('على وشك البدء', style: s);
    String p(int n) => n.toString().padLeft(2, '0');
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (d.inDays > 0) Text('${d.inDays} يوم ', style: s),
      Text('${p(d.inHours % 24)}:${p(d.inMinutes % 60)}:${p(d.inSeconds % 60)}', style: s, textDirection: TextDirection.ltr),
    ]);
  }
}

String stLabel(Fx f) {
  const m = {'NS': 'لم تبدأ', 'TBD': 'يُحدد لاحقًا', '1H': 'الشوط الأول', 'HT': 'استراحة', '2H': 'الشوط الثاني', 'ET': 'وقت إضافي', 'BT': 'استراحة', 'P': 'ضربات الترجيح', 'FT': 'انتهت', 'AET': 'انتهت بعد الإضافي', 'PEN': 'انتهت بالترجيح', 'PST': 'مؤجلة', 'CANC': 'ملغاة', 'SUSP': 'متوقفة', 'INT': 'متوقفة', 'ABD': 'مُلغاة', 'AWD': 'نتيجة إدارية', 'WO': 'انسحاب', 'LIVE': 'مباشر'};
  return m[f.st] ?? f.st;
}

Widget scoreBox(Fx f, {Color? c, double sz = 26}) {
  final t = TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: sz);
  if (f.live || f.done) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(mainAxisSize: MainAxisSize.min, children: [Text('${f.hg ?? 0}', style: t), Text('  -  ', style: t), Text('${f.ag ?? 0}', style: t)]),
      const SizedBox(height: 4),
      Text(f.live && f.min != null && f.st != 'HT' ? "${stLabel(f)} · ${f.min}'" : stLabel(f), style: TextStyle(color: f.live ? (c ?? red) : c, fontSize: 12, fontWeight: FontWeight.w600)),
    ]);
  }
  final pending = f.st == 'NS' || f.st == 'TBD';
  return Column(mainAxisSize: MainAxisSize.min, children: [
    Text(hm(f.time), style: t),
    Text(dmy(f.time), style: TextStyle(color: c, fontSize: 12)),
    pending ? Countdown(f.time, color: c) : Text(stLabel(f), style: TextStyle(color: c ?? red, fontSize: 12, fontWeight: FontWeight.w700)),
  ]);
}

Widget teamCol(Map t, {Color? c, double s = 44}) => Expanded(
    child: Column(children: [
      Logo(t['logo'] as String?, s: s),
      const SizedBox(height: 6),
      Text('${t['name']}', maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: c)),
    ]));

class MatchCard extends ConsumerWidget {
  const MatchCard(this.f, {super.key});
  final Fx f;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final fav = ref.watch(favP).contains('m:${f.id}');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Material(
        color: cs.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: f.live ? red : cs.outlineVariant)),
        child: InkWell(
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MatchPage(f.id))),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 4, 14),
            child: Column(children: [
              Row(children: [
                Expanded(child: Text(f.league, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12))),
                IconButton(visualDensity: VisualDensity.compact, icon: Icon(fav ? Icons.star : Icons.star_border, color: fav ? Colors.amber : null), onPressed: () => ref.read(favP.notifier).toggle('m:${f.id}')),
              ]),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                teamCol(f.h),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: scoreBox(f)),
                teamCol(f.a),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
