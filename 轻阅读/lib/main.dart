import 'dart:io';
import 'package:flutter/material.dart';
import 'pages/bookshelf_page.dart';
import 'pages/login_page.dart';
import 'pages/settings_page.dart';
import 'pages/source_management_page.dart';
import 'state/app_state.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const QingReadRoot());
}

class QingReadRoot extends StatefulWidget {
  const QingReadRoot({super.key});

  @override
  State<QingReadRoot> createState() => _QingReadRootState();
}

class _QingReadRootState extends State<QingReadRoot>
    with WidgetsBindingObserver {
  final AppState _appState = AppState();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appState.init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _appState.wsSync.disconnect();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _appState.pauseBackgroundWork();
    } else if (state == AppLifecycleState.resumed) {
      _appState.resumeBackgroundWork();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _appState,
      builder: (context, _) {
        final lightScheme = ColorScheme.fromSeed(
          seedColor: _appState.seedColor,
          brightness: Brightness.light,
        );
        final darkScheme = ColorScheme.fromSeed(
          seedColor: _appState.seedColor,
          brightness: Brightness.dark,
        );

        final isWin = Platform.isWindows;
        final winFont = isWin ? 'Microsoft YaHei UI' : null;
        final winFallback =
            isWin ? const ['Microsoft YaHei UI', 'Microsoft YaHei', 'SimSun'] : null;

        return MaterialApp(
          title: '轻阅读',
          locale: const Locale('zh', 'CN'),
          debugShowCheckedModeBanner: false,
          themeMode: _appState.themeMode,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: lightScheme,
            fontFamily: winFont,
            fontFamilyFallback: winFallback,
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorScheme: darkScheme,
            fontFamily: winFont,
            fontFamilyFallback: winFallback,
          ),
          home: !_appState.initialized
              ? const Scaffold(
                  body: Center(child: CircularProgressIndicator()),
                )
              : (_appState.isLoggedIn
                  ? HomeShell(appState: _appState)
                  : LoginPage(appState: _appState)),
        );
      },
    );
  }
}

class HomeShell extends StatefulWidget {
  final AppState appState;

  const HomeShell({super.key, required this.appState});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      BookshelfPage(appState: widget.appState),
      SourceManagementPage(appState: widget.appState),
      SettingsPage(appState: widget.appState),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _tabIndex,
        children: pages,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) {
          setState(() => _tabIndex = idx);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.auto_stories_outlined),
            selectedIcon: Icon(Icons.auto_stories_rounded),
            label: '书架',
          ),
          NavigationDestination(
            icon: Icon(Icons.extension_outlined),
            selectedIcon: Icon(Icons.extension_rounded),
            label: '书源',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: '我的',
          ),
        ],
      ),
    );
  }
}
