import 'package:flutter/material.dart';
import '../state/app_state.dart';
import '../widgets/reading_heatmap_card.dart';
import 'appearance_settings_page.dart';
import 'login_page.dart';
import 'reading_stats_page.dart';
import 'replace_rule_page.dart';

class SettingsPage extends StatelessWidget {
  final AppState appState;

  const SettingsPage({super.key, required this.appState});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final server = appState.server;

    return Scaffold(
      appBar: AppBar(
        title: const Text('我的', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            elevation: 0,
            color: cs.primaryContainer.withValues(alpha: 0.45),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
            ),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: cs.primary,
                    foregroundColor: cs.onPrimary,
                    child: const Icon(Icons.auto_stories_rounded),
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
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: cs.onSurfaceVariant),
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
                                color: appState.wsConnected
                                    ? Colors.green
                                    : cs.outline,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              appState.wsConnected
                                  ? '多端实时同步已连接'
                                  : '实时同步重连中...',
                              style: TextStyle(
                                fontSize: 11,
                                color: appState.wsConnected
                                    ? Colors.green.shade700
                                    : cs.onSurfaceVariant,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  FilledButton.tonal(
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
                    child: const Text('修改'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          // Reading stats & GitHub heatmap directly on first-level "我的" page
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
          Card(
            elevation: 0,
            color: cs.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.palette_outlined),
                  title: const Text('外观与主题'),
                  subtitle: const Text('MD3 主题色、自定义配色、深浅色模式'),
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
                const Divider(height: 1, indent: 56),
                ListTile(
                  leading: const Icon(Icons.auto_fix_high_rounded),
                  title: const Text('净化替换规则'),
                  subtitle: const Text('管理 NAS 去广告与正文替换规则'),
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
            elevation: 0,
            color: cs.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.sync_rounded),
                  title: const Text('立即同步书架与书源'),
                  onTap: () async {
                    await appState.refreshAll();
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
                  title: Text('轻阅读 MD3'),
                  subtitle: Text('v1.2.0 · 适配 autobcb/read 3.4.1 (/api/5)'),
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
