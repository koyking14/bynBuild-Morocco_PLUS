import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'data.dart';
import 'match_page.dart';
import 'notify.dart';
import 'pages.dart';
import 'widgets.dart';

final navKey = GlobalKey<NavigatorState>();
final msgKey = GlobalKey<ScaffoldMessengerState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadKey();
  void open(int id) => navKey.currentState?.push(MaterialPageRoute(builder: (_) => MatchPage(id)));
  await initFb(
    onOpen: open,
    onFg: (t, b, id) => msgKey.currentState?.showSnackBar(SnackBar(
        content: Text('$t\n$b'),
        duration: const Duration(seconds: 6),
        action: id == null ? null : SnackBarAction(label: 'عرض', onPressed: () => open(id)))),
  );
  runApp(const ProviderScope(child: App()));
}

ThemeData _theme(Brightness b) {
  final d = b == Brightness.dark;
  final base = ThemeData(useMaterial3: true, brightness: b, colorScheme: ColorScheme.fromSeed(seedColor: red, brightness: b, primary: d ? const Color(0xFFE5484D) : red, secondary: green));
  return base.copyWith(
    scaffoldBackgroundColor: d ? const Color(0xFF0F1113) : const Color(0xFFF4F5F7),
    textTheme: GoogleFonts.tajawalTextTheme(base.textTheme),
    appBarTheme: AppBarTheme(backgroundColor: d ? const Color(0xFF15181B) : Colors.white, surfaceTintColor: Colors.transparent, centerTitle: true),
  );
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'المغرب+',
        debugShowCheckedModeBanner: false,
        navigatorKey: navKey,
        scaffoldMessengerKey: msgKey,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        home: const Shell(),
      );
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellS();
}

class _ShellS extends State<Shell> {
  int i = 0;
  @override
  Widget build(BuildContext context) {
    const pages = [HomePage(), MatchesPage(), TeamsPage(), AlertsPage(), FavoritesPage()];
    return Scaffold(
      appBar: AppBar(
          title: const Text.rich(TextSpan(children: [
        TextSpan(text: 'المغرب', style: TextStyle(color: red, fontWeight: FontWeight.w900)),
        TextSpan(text: '+', style: TextStyle(color: green, fontWeight: FontWeight.w900)),
      ]))),
      body: pages[i],
      bottomNavigationBar: NavigationBar(selectedIndex: i, onDestinationSelected: (v) => setState(() => i = v), destinations: const [
        NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'الرئيسية'),
        NavigationDestination(icon: Icon(Icons.calendar_month_outlined), selectedIcon: Icon(Icons.calendar_month), label: 'المباريات'),
        NavigationDestination(icon: Icon(Icons.groups_outlined), selectedIcon: Icon(Icons.groups), label: 'المنتخبات'),
        NavigationDestination(icon: Icon(Icons.notifications_outlined), selectedIcon: Icon(Icons.notifications), label: 'التنبيهات'),
        NavigationDestination(icon: Icon(Icons.star_border), selectedIcon: Icon(Icons.star), label: 'المفضلة'),
      ]),
    );
  }
}
