import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'pages/bookshelf_page.dart';
import 'pages/bookstore_page.dart';
import 'pages/login_page.dart';
import 'pages/nas_warehouse_page.dart';
import 'pages/search_page.dart';
import 'pages/settings_page.dart';
import 'services/display_rate_service.dart';
import 'state/app_state.dart';
import 'theme/studio_theme.dart';
import 'widgets/windows_title_bar.dart';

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
      DisplayRateService.instance.notifyUserInteraction();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _appState,
      builder: (context, _) {
        final useDefaultPaper =
            !_appState.useCustomSeedColor && _appState.seedColorIndex == 0;

        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) =>
              DisplayRateService.instance.notifyUserInteraction(),
          onPointerMove: (_) =>
              DisplayRateService.instance.notifyUserInteraction(),
          onPointerSignal: (_) =>
              DisplayRateService.instance.notifyUserInteraction(),
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n is ScrollStartNotification ||
                  n is ScrollUpdateNotification ||
                  n is OverscrollNotification) {
                DisplayRateService.instance.notifyUserInteraction();
              }
              return false;
            },
            child: MaterialApp(
              title: '轻阅读',
              locale: const Locale('zh', 'CN'),
              debugShowCheckedModeBanner: false,
              themeMode: _appState.themeMode,
              theme: StudioTheme.build(
                brightness: Brightness.light,
                accentColor: _appState.seedColor,
                useDefaultPaperAccent: useDefaultPaper,
              ),
              darkTheme: StudioTheme.build(
                brightness: Brightness.dark,
                accentColor: _appState.seedColor,
                useDefaultPaperAccent: useDefaultPaper,
              ),
              builder: (context, child) {
                return WindowsWindowShell(
                  child: child ?? const SizedBox.shrink(),
                );
              },
              home: !_appState.initialized
                  ? const Scaffold(
                      body: Center(child: CircularProgressIndicator()),
                    )
                  : (_appState.isLoggedIn
                      ? HomeShell(appState: _appState)
                      : LoginPage(appState: _appState)),
            ),
          ),
        );
      },
    );
  }
}

class _OpenSearchIntent extends Intent {
  const _OpenSearchIntent();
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
  void initState() {
    super.initState();
    widget.appState.refreshNasWarehouseRecursive();
  }

  void _openSearch() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SearchPage(appState: widget.appState),
      ),
    );
  }

  void _switchTab(int idx) {
    setState(() => _tabIndex = idx);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 840;
    final p = StudioPalette.of(context);

    final pages = [
      BookshelfPage(
        appState: widget.appState,
        onOpenWarehouse: () => _switchTab(1),
      ),
      NasWarehousePage(
        appState: widget.appState,
        onOpenSearch: _openSearch,
      ),
      BookstorePage(appState: widget.appState),
      SettingsPage(appState: widget.appState),
    ];

    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _OpenSearchIntent(),
        SingleActivator(LogicalKeyboardKey.keyK, meta: true):
            _OpenSearchIntent(),
      },
      child: Actions(
        actions: {
          _OpenSearchIntent: CallbackAction<_OpenSearchIntent>(
            onInvoke: (_) {
              _openSearch();
              return null;
            },
          ),
        },
        child: Focus(
          autofocus: true,
          child: isWide
              ? Scaffold(
                  body: Row(
                    children: [
                      _DesktopSidebar(
                        appState: widget.appState,
                        selectedIndex: _tabIndex,
                        onSelect: _switchTab,
                        onOpenSearch: _openSearch,
                      ),
                      Expanded(
                        child: IndexedStack(
                          index: _tabIndex,
                          children: pages,
                        ),
                      ),
                    ],
                  ),
                )
              : Scaffold(
                  body: IndexedStack(
                    index: _tabIndex,
                    children: pages,
                  ),
                  bottomNavigationBar: Container(
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: p.border)),
                    ),
                    child: NavigationBar(
                      height: 64,
                      selectedIndex: _tabIndex,
                      onDestinationSelected: _switchTab,
                      destinations: const [
                        NavigationDestination(
                          icon: Icon(Icons.auto_stories_outlined),
                          selectedIcon: Icon(Icons.auto_stories_rounded),
                          label: '书架',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.library_books_outlined),
                          selectedIcon: Icon(Icons.library_books_rounded),
                          label: '书库',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.storefront_outlined),
                          selectedIcon: Icon(Icons.storefront_rounded),
                          label: '书城',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.person_outline_rounded),
                          selectedIcon: Icon(Icons.person_rounded),
                          label: '我的',
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class _DesktopSidebar extends StatelessWidget {
  final AppState appState;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onOpenSearch;

  const _DesktopSidebar({
    required this.appState,
    required this.selectedIndex,
    required this.onSelect,
    required this.onOpenSearch,
  });

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AnimatedBuilder(
      animation: appState,
      builder: (context, _) {
        final user = appState.server.username;
        return Container(
          width: 232,
          decoration: BoxDecoration(
            color: p.sidebar,
            border: Border(
              top: BorderSide(color: p.border.withValues(alpha: 0.6)),
              right: BorderSide(color: p.border),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Brand header with frosted-glass book logo
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 16),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: p.border),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.asset(
                          'assets/icon/app_icon.png',
                          fit: BoxFit.cover,
                          filterQuality: FilterQuality.high,
                        ),
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '轻阅读',
                            style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w700,
                              color: p.ink,
                              letterSpacing: 0.4,
                            ),
                          ),
                          Text(
                            '私人书房 · NAS 书库',
                            style: TextStyle(fontSize: 11, color: p.ink3),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              // Quick search pill (Ctrl+K)
              Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: Material(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(11),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(11),
                    onTap: onOpenSearch,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.search_rounded, size: 16, color: p.ink3),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '搜书架、书库或找书…',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: p.ink3),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: p.surfaceSoft,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(color: p.border),
                            ),
                            child: Text(
                              'Ctrl K',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                color: p.ink3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
                child: Text(
                  '藏书与阅读',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: p.ink3,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              _SidebarNavItem(
                icon: Icons.auto_stories_outlined,
                selectedIcon: Icons.auto_stories_rounded,
                label: '我的书架',
                badge: '${appState.bookshelf.length}',
                selected: selectedIndex == 0,
                onTap: () => onSelect(0),
              ),
              _SidebarNavItem(
                icon: Icons.library_books_outlined,
                selectedIcon: Icons.library_books_rounded,
                label: 'NAS 书库',
                selected: selectedIndex == 1,
                onTap: () => onSelect(1),
              ),
              _SidebarNavItem(
                icon: Icons.storefront_outlined,
                selectedIcon: Icons.storefront_rounded,
                label: '电子书城',
                selected: selectedIndex == 2,
                onTap: () => onSelect(2),
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
                child: Text(
                  '管理',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: p.ink3,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              _SidebarNavItem(
                icon: Icons.tune_rounded,
                selectedIcon: Icons.tune_rounded,
                label: '我的与书源',
                selected: selectedIndex == 3,
                onTap: () => onSelect(3),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.border),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 15,
                      backgroundColor: p.accentSoft,
                      foregroundColor: p.accent,
                      child: Text(
                        (user.isEmpty ? 'U' : user.substring(0, 1))
                            .toUpperCase(),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user.isEmpty ? '书房主人' : user,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: p.ink,
                            ),
                          ),
                          Row(
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: appState.wsConnected
                                      ? p.sage
                                      : p.ink3,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                appState.wsConnected ? '同步在线' : 'NAS 私有库',
                                style: TextStyle(fontSize: 10.5, color: p.ink3),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      iconSize: 18,
                      tooltip: isDark ? '切换暖白纸感' : '切换午夜书房',
                      icon: Icon(
                        isDark
                            ? Icons.light_mode_outlined
                            : Icons.dark_mode_outlined,
                        color: p.ink2,
                      ),
                      onPressed: () {
                        appState.setThemeMode(
                          isDark ? ThemeMode.light : ThemeMode.dark,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SidebarNavItem extends StatefulWidget {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final String? badge;
  final bool selected;
  final VoidCallback onTap;

  const _SidebarNavItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    this.badge,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_SidebarNavItem> createState() => _SidebarNavItemState();
}

class _SidebarNavItemState extends State<_SidebarNavItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final bg = widget.selected
        ? p.surface
        : (_hovered ? p.surface.withValues(alpha: 0.55) : Colors.transparent);

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: widget.selected ? p.border : Colors.transparent,
              ),
            ),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 3,
                  height: widget.selected ? 16 : 0,
                  margin: const EdgeInsets.only(right: 8),
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                Icon(
                  widget.selected ? widget.selectedIcon : widget.icon,
                  size: 18,
                  color: widget.selected ? accent : p.ink2,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.label,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight:
                          widget.selected ? FontWeight.w600 : FontWeight.w500,
                      color: widget.selected ? p.ink : p.ink2,
                    ),
                  ),
                ),
                if (widget.badge != null)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: widget.selected
                          ? accent.withValues(alpha: 0.14)
                          : p.surfaceSoft,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      widget.badge!,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: widget.selected ? accent : p.ink3,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
