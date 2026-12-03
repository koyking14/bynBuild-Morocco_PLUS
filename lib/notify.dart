import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _k = String.fromEnvironment('FB_API_KEY');
const _a = String.fromEnvironment('FB_APP_ID');
const _s = String.fromEnvironment('FB_SENDER_ID');
const _p = String.fromEnvironment('FB_PROJECT_ID');
bool fbReady = false;

const evs = {
  'start': 'بداية المباراة',
  'goal': 'هدف',
  'var': 'إلغاء هدف (VAR)',
  'pen': 'ضربة جزاء',
  'red': 'بطاقة حمراء',
  'ht': 'نهاية الشوط',
  'end': 'نهاية المباراة',
  'r24': 'تذكير قبل 24 ساعة',
  'r1': 'تذكير قبل ساعة',
  'r15': 'تذكير قبل 15 دقيقة',
};

Future<void> setTopic(String t, bool on) async {
  if (!fbReady) return;
  try {
    final m = FirebaseMessaging.instance;
    on ? await m.subscribeToTopic(t) : await m.unsubscribeFromTopic(t);
  } catch (_) {}
}

int? _fid(RemoteMessage m) => int.tryParse('${m.data['fixtureId']}');

Future<void> initFb({required void Function(int) onOpen, required void Function(String, String, int?) onFg}) async {
  if (_k.isEmpty || _a.isEmpty || _p.isEmpty) return;
  try {
    await Firebase.initializeApp(options: const FirebaseOptions(apiKey: _k, appId: _a, messagingSenderId: _s, projectId: _p));
    fbReady = true;
    await FirebaseMessaging.instance.requestPermission();
    final p = await SharedPreferences.getInstance();
    if (p.getBool('init') != true) {
      for (final e in evs.keys) {
        await setTopic('ev_$e', true);
      }
      await p.setBool('init', true);
    }
    FirebaseMessaging.onMessage.listen((m) => onFg(m.notification?.title ?? '', m.notification?.body ?? '', _fid(m)));
    FirebaseMessaging.onMessageOpenedApp.listen((m) {
      final i = _fid(m);
      if (i != null) onOpen(i);
    });
    final first = await FirebaseMessaging.instance.getInitialMessage();
    final i = first == null ? null : _fid(first);
    if (i != null) Future.delayed(const Duration(milliseconds: 800), () => onOpen(i));
  } catch (_) {}
}
