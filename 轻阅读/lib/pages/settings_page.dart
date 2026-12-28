import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/display_rate_service.dart';
import '../state/app_state.dart';
import '../theme/studio_theme.dart';
import '../widgets/reading_heatmap_card.dart';
import '../widgets/zlib_sheets.dart';
import 'appearance_settings_page.dart';
import 'login_page.dart';
import 'reader_page.dart';
import 'reading_stats_page.dart';
import 'replace_rule_page.dart';
import 'source_management_page.dart';

class SettingsPage extends StatelessWidget {
  final AppState appState;

  const SettingsPage({super.key, required this.appState});

  Future<void> _showArchiveTasksDialog(BuildContext context) async {
    final p = StudioPalette.of(context);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => FutureBuilder<List<ArchiveTaskItem>>(
        future: appState.api.listArchiveTasks(
          baseUrl: appState.server.baseUrl,
          accessToken: appState.server.accessToken,
        ),
        builder: (ctx, snap) {
          final tasks = snap.data ?? const [];
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      'NAS 归档任务记录',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: p.ink,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (snap.connectionState == ConnectionState.waiting)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (tasks.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: Text(
                      '暂无归档记录。长按/右键任意网文或读到最新章即可一键归档为本地 EPUB / CBZ 存入 NAS。',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.ink3, fontSize: 13),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 420),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: tasks.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final t = tasks[i];
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '${t.bookName} (${t.format.toUpperCase()})',
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                          ),
                          subtitle: Text(t.message, style: TextStyle(fontSize: 12, color: p.ink2)),
                          trailing: t.savedPath.isNotEmpty
                              ? FilledButton.tonal(
                                  onPressed: () async {
                                    Navigator.pop(ctx);
                                    try {
                                      final book = await appState.openNasWarehouseItem(
                                        t.savedPath,
                                        addToShelf: true,
                                      );
                                      if (!context.mounted) return;
                                      await Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) => ReaderPage(
                                            appState: appState,
                                            book: book,
                                          ),
                                        ),
                                      );
                                    } catch (_) {}
                                  },
                                  child: const Text('打开'),
                                )
                              : Text(t.status, style: TextStyle(fontSize: 12, color: p.ink3)),
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final p = StudioPalette.of(context);
    final server = appState.server;

    return Scaffold(
      appBar: AppBar(
        title: const Text('我的与书源'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: p.border),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(13),
                      child: Image.asset(
                        'assets/icon/app_icon.png',
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          server.username.isEmpty ? '未登录' : server.username,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          server.baseUrl.isEmpty ? '未配置 NAS 地址' : server.baseUrl,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, color: p.ink2),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: appState.wsConnected ? p.sage : p.ink3,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              appState.wsConnected
                                  ? 'NAS 实时同步已连接'
                                  : '实时同步待机中',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: appState.wsConnected ? p.sage : p.ink3,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => LoginPage(
                            appState: appState,
                            allowClose: true,
                          ),
                        ),
                      );
                    },
                    child: const Text('服务器'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          ReadingHeatmapCard(
            appState: appState,
            onViewDetail: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ReadingStatsPage(appState: appState),
                ),
              );
            },
          ),
          const SizedBox(height: 16),
          // 书源与内容工具（从底部主导航优雅收纳至此）
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                AnimatedBuilder(
                  animation: appState.zlib,
                  builder: (_, __) {
                    final z = appState.zlib;
                    final s = z.currentSession;
                    final sub = z.isLoggedIn
                        ? '${s!.displayName}${s.quotaKnown ? ' · 今日余 ${s.dailyRemaining}/${s.downloadsLimit}' : ''} · ${z.activeHost}'
                        : '未登录 · 当前镜像 ${z.activeHost}（支持密码或 Cookie 导入）';
                    return ListTile(
                      leading: Icon(Icons.storefront_outlined, color: p.accent),
                      title: const Text('Z-Library 电子书城账号与镜像'),
                      subtitle: Text(
                        sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: p.ink3),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => showZlibAccountSheet(context, appState),
                    );
                  },
                ),
                const Divider(height: 1, indent: 56),
                ListTile(
                  leading: Icon(Icons.extension_outlined, color: p.accent),
                  title: const Text('书源管理与在线调试'),
                  subtitle: Text(
                    '共 ${appState.sources.length} 个书源 · 批量启停 / 分组 / 调试 / WebView',
                    style: TextStyle(fontSize: 12, color: p.ink3),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            SourceManagementPage(appState: appState),
                      ),
                    );
                  },
                ),
                const Divider(height: 1, indent: 56),
                ListTile(
                  leading: Icon(Icons.inventory_2_outlined, color: p.sage),
                  title: const Text('NAS 归档任务记录'),
                  subtitle: Text(
                    '查看网文转 EPUB / 漫源转 CBZ 归档进度',
                    style: TextStyle(fontSize: 12, color: p.ink3),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _showArchiveTasksDialog(context),
                ),
                const Divider(height: 1, indent: 56),
                ListTile(
                  leading: const Icon(Icons.auto_fix_high_rounded),
                  title: const Text('净化替换规则'),
                  subtitle: Text(
                    '管理 NAS 去广告与正文净化规则',
                    style: TextStyle(fontSize: 12, color: p.ink3),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ReplaceRulePage(appState: appState),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                AnimatedBuilder(
                  animation: DisplayRateService.instance,
                  builder: (_, __) => ListTile(
                    leading: const Icon(Icons.palette_outlined),
                    title: const Text('外观与可变刷新率 (120Hz)'),
                    subtitle: Text(
                      '温润纸感主题 · ${DisplayRateService.instance.mode.label}',
                      style: TextStyle(fontSize: 12, color: p.ink3),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              AppearanceSettingsPage(appState: appState),
                        ),
                      );
                    },
                  ),
                ),
                const Divider(height: 1, indent: 56),
                ListTile(
                  leading: const Icon(Icons.sync_rounded),
                  title: const Text('立即同步书架与 NAS 仓库'),
                  onTap: () async {
                    await Future.wait([
                      appState.refreshAll(),
                      appState.refreshNasWarehouseRecursive(),
                    ]);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('同步完成')),
                      );
                    }
                  },
                ),
                const Divider(height: 1, indent: 56),
                const ListTile(
                  leading: Icon(Icons.info_outline_rounded),
                  title: Text('轻阅读 · 私人书房'),
                  subtitle: Text('v3.0.0 · NAS 仓库 / 专业漫画 / 网文归档 / 智能可变高刷'),
                ),
                const Divider(height: 1, indent: 56),
                ListTile(
                  leading: Icon(Icons.logout_rounded, color: cs.error),
                  title: Text(
                    '退出登录',
                    style: TextStyle(color: cs.error),
                  ),
                  onTap: appState.logout,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
