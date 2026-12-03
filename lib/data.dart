import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'notify.dart';

const _configuredApiBase = String.fromEnvironment('API_BASE_URL');
const _firebaseProjectId = String.fromEnvironment('FB_PROJECT_ID');

String get _apiBaseUrl {
  if (_configuredApiBase.isNotEmpty) return _configuredApiBase;
  if (_firebaseProjectId.isNotEmpty) {
    return 'https://us-central1-$_firebaseProjectId.cloudfunctions.net/api';
  }
  return '';
}

const _live = ['1H', '2H', 'HT', 'ET', 'BT', 'P', 'LIVE', 'INT'];
const _done = ['FT', 'AET', 'PEN'];

String msg(Object e) => e is String ? e : 'تعذّر الاتصال، تحقق من الإنترنت وحاول مجددًا';
// Keep Moroccan time correct even when the phone is set to another timezone.
final _moroccoTimezone = (() {
  tzdata.initializeTimeZones();
  return tz.getLocation('Africa/Casablanca');
})();
DateTime ma(DateTime t) => tz.TZDateTime.from(t.toUtc(), _moroccoTimezone);
String hm(DateTime t) => DateFormat('HH:mm', 'en').format(ma(t));
String dmy(DateTime t) => DateFormat('yyyy/MM/dd', 'en').format(ma(t));
String ymd(DateTime t) => DateFormat('yyyy-MM-dd', 'en').format(ma(t));

String catLabel(String n) {
  final l = n.toLowerCase();
  final w = RegExp(r'\bw\b|women').hasMatch(l);
  final u = RegExp(r'u-?(\d+)').firstMatch(l);
  final b = l.contains('futsal')
      ? 'كرة القدم داخل القاعة'
      : l.contains('beach')
          ? 'كرة القدم الشاطئية'
          : u != null
              ? (u.group(1) == '23' ? 'الأولمبي U23' : 'U${u.group(1)}')
              : 'المنتخب الأول';
  return '$b ${w ? 'سيدات' : 'رجال'}';
}

class Team {
  final int id;
  final String name, logo;
  Team(this.id, this.name, this.logo);
  String get label => catLabel(name);
}

class Fx {
  final Map<String, dynamic> j;
  Fx(this.j);
  int get id => j['fixture']['id'] as int;
  String get st => (j['fixture']['status']['short'] as String?) ?? '';
  int? get min => j['fixture']['status']['elapsed'] as int?;
  DateTime get time => DateTime.parse(j['fixture']['date'] as String);
  Map get h => j['teams']['home'] as Map;
  Map get a => j['teams']['away'] as Map;
  int? get hg => j['goals']['home'] as int?;
  int? get ag => j['goals']['away'] as int?;
  bool get live => _live.contains(st);
  bool get done => _done.contains(st);
  String get league => (j['league']['name'] as String?) ?? '';
  String get round => (j['league']['round'] as String?) ?? '-';
  String get venue => (j['fixture']['venue']['name'] as String?) ?? '-';
  String get city => (j['fixture']['venue']['city'] as String?) ?? '-';
  String get referee => (j['fixture']['referee'] as String?) ?? '-';
  List get events => (j['events'] as List?) ?? [];
  List get lineups => (j['lineups'] as List?) ?? [];
  List get stats => (j['statistics'] as List?) ?? [];
}

Future<List> apiGet(String path, [Map<String, String>? q]) async {
  final base = _apiBaseUrl;
  if (base.isEmpty) {
    throw 'خادم البيانات غير مضبوط. يجب نشر Backend ثم تحديد API_BASE_URL أو FB_PROJECT_ID في إعدادات البناء.';
  }
  final params = <String, String>{'path': path.replaceFirst(RegExp(r'^/+'), ''), ...?q};
  late final Uri uri;
  try {
    uri = Uri.parse(base.trim()).replace(queryParameters: params);
  } catch (_) {
    throw 'عنوان خادم البيانات غير صالح. راجع API_BASE_URL في إعدادات بناء التطبيق.';
  }
  final r = await http.get(uri).timeout(const Duration(seconds: 25));
  if (r.statusCode == 404) {
    throw 'دالة Firebase المسماة api غير موجودة (404). غالبًا لم يتم نشر Cloud Function، أو أن FB_PROJECT_ID / API_BASE_URL يشير إلى مشروع أو منطقة خاطئة. نشر APK وحده لا ينشر الخادم.';
  }
  Map<String, dynamic> d;
  try {
    final decoded = jsonDecode(r.body);
    if (decoded is! Map<String, dynamic>) throw const FormatException('Expected JSON object');
    d = decoded;
  } catch (_) {
    throw 'استجابة غير صالحة من خادم البيانات (${r.statusCode}). تحقق من رابط Cloud Function وحالة نشرها.';
  }
  if (r.statusCode != 200) {
    final errors = d['errors'];
    if (errors is Map && errors.isNotEmpty) throw 'خادم البيانات: ${errors.values.first}';
    throw 'خطأ من خادم البيانات (${r.statusCode})';
  }
  final e = d['errors'];
  if (e is Map && e.isNotEmpty) throw 'رفض API-Football الطلب: ${e.values.first}';
  final response = d['response'];
  if (response is! List) throw 'تنسيق البيانات المستلمة غير صحيح';
  return response;
}

Future<List<Fx>> _fx(Map<String, String> q) async => [for (final x in await apiGet('/fixtures', q)) Fx(x as Map<String, dynamic>)];

final teamsP = FutureProvider<List<Team>>((ref) async {
  final r = await apiGet('/teams', {'search': 'morocco'});
  final l = [
    for (final x in r)
      if (x['team']['national'] == true && (x['team']['name'] as String).toLowerCase().startsWith('morocco'))
        Team(x['team']['id'] as int, x['team']['name'] as String, (x['team']['logo'] as String?) ?? '')
  ];
  l.sort((a, b) => a.name.length.compareTo(b.name.length));
  return l;
});

Future<List<Fx>> _mine(Ref ref, Map<String, String> q) async {
  final ids = (await ref.read(teamsP.future)).map((t) => t.id).toSet();
  final l = await _fx(q);
  return l.where((f) => ids.contains(f.h['id']) || ids.contains(f.a['id'])).toList()..sort((a, b) => a.time.compareTo(b.time));
}

final dayP = FutureProvider.autoDispose.family<List<Fx>, String>((ref, d) => _mine(ref, {'date': d, 'timezone': 'Africa/Casablanca'}));

final liveP = StreamProvider.autoDispose<List<Fx>>((ref) async* {
  var first = true;
  while (true) {
    try {
      final l = await _mine(ref, {'live': 'all'});
      first = false;
      yield l;
    } catch (e) {
      if (first) rethrow;
    }
    await Future.delayed(const Duration(minutes: 2));
  }
});

final detailP = StreamProvider.autoDispose.family<Fx, int>((ref, id) async* {
  var first = true;
  while (true) {
    Fx? f;
    try {
      final rows = await apiGet('/fixtures', {'ids': '$id'});
      if (rows.isEmpty) throw 'لم تصل بيانات هذه المباراة من المزود';
      f = Fx(rows.first as Map<String, dynamic>);
      first = false;
      yield f;
    } catch (e) {
      if (first) rethrow;
    }
    if (f != null && f.done) return;
    await Future.delayed(Duration(minutes: f != null && f.live ? 2 : 10));
  }
});

final h2hP = FutureProvider.autoDispose.family<List<Fx>, String>((ref, k) => _fx({'h2h': k, 'last': '10'}));

final teamFxP = FutureProvider.autoDispose.family<List<Fx>, int>((ref, id) async {
  final r = await Future.wait([_fx({'team': '$id', 'next': '10'}), _fx({'team': '$id', 'last': '10'})]);
  return [...r[0], ...r[1]]..sort((a, b) => a.time.compareTo(b.time));
});

final squadP = FutureProvider.autoDispose.family<Map, int>((ref, id) async {
  final r = await apiGet('/players/squads', {'team': '$id'});
  String? coach;
  try {
    final c = await apiGet('/coachs', {'team': '$id'});
    if (c.isNotEmpty) coach = c.first['name'] as String?;
  } catch (_) {}
  return {'players': r.isEmpty ? [] : r.first['players'], 'coach': coach};
});

class StrSet extends Notifier<Set<String>> {
  StrSet(this.k, this.init);
  final String k;
  final Set<String> init;
  @override
  Set<String> build() {
    SharedPreferences.getInstance().then((p) {
      final l = p.getStringList(k);
      if (l != null) state = l.toSet();
    });
    return init;
  }

  Future<void> put(Set<String> s) async {
    state = s;
    (await SharedPreferences.getInstance()).setStringList(k, s.toList());
  }

  void toggle(String x) => put(state.contains(x) ? ({...state}..remove(x)) : {...state, x});
}

final favP = NotifierProvider<StrSet, Set<String>>(() => StrSet('fav', <String>{}));
final subTeamsP = NotifierProvider<StrSet, Set<String>>(() => StrSet('st', <String>{}));
final subEvP = NotifierProvider<StrSet, Set<String>>(() => StrSet('se', evs.keys.toSet()));

final favFxP = FutureProvider.autoDispose<List<Fx>>((ref) async {
  final ids = ref.watch(favP).where((e) => e.startsWith('m:')).map((e) => e.substring(2)).take(20).toList();
  if (ids.isEmpty) return [];
  return (await _fx({'ids': ids.join('-')}))..sort((a, b) => a.time.compareTo(b.time));
});
