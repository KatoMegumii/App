import 'package:flutter/material.dart';
import '../state/app_state.dart';
import 'login_page.dart';

class SettingsPage extends StatelessWidget {
  final AppState appState;

  const SettingsPage({super.key, required this.appState});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final active = appState.activeProfile;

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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 24,
                        backgroundColor: cs.primary,
                        foregroundColor: cs.onPrimary,
                        child: const Icon(Icons.dns_rounded),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              active?.label ?? '未连接服务器',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              active == null
                                  ? '请先登录 NAS 后端'
                                  : '${active.username} · ${active.baseUrl}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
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
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('添加内/外网线路'),
                      ),
                      OutlinedButton.icon(
                        onPressed: appState.refreshAll,
                        icon: const Icon(Icons.sync_rounded, size: 18),
                        label: Text('已启用 ${appState.sources.length} 书源'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (appState.profiles.length > 1) ...[
            const SizedBox(height: 18),
            Text(
              '快捷切换 NAS 线路',
              style: Theme.of(context)
                  .textTheme
                  .titleSmall
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            Card(
              elevation: 0,
              color: cs.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                children: appState.profiles.map((p) {
                  final isCurrent = p.id == active?.id;
                  return ListTile(
                    leading: Icon(
                      isCurrent
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      color: isCurrent ? cs.primary : cs.outline,
                    ),
                    title: Text(p.label),
                    subtitle: Text(
                      p.baseUrl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline_rounded),
                      onPressed: () => appState.removeProfile(p.id),
                    ),
                    onTap: () => appState.switchProfile(p.id),
                  );
                }).toList(),
              ),
            ),
          ],
          const SizedBox(height: 20),
          Text(
            'Material Design 3 外观',
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          Card(
            elevation: 0,
            color: cs.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '深浅色模式',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<ThemeMode>(
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.system,
                          label: Text('跟随系统'),
                          icon: Icon(Icons.brightness_auto_rounded),
                        ),
                        ButtonSegment(
                          value: ThemeMode.light,
                          label: Text('浅色'),
                          icon: Icon(Icons.light_mode_rounded),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          label: Text('深色'),
                          icon: Icon(Icons.dark_mode_rounded),
                        ),
                      ],
                      selected: {appState.themeMode},
                      onSelectionChanged: (set) {
                        appState.setThemeMode(set.first);
                      },
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'MD3 主题强调色',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: List.generate(kSeedColors.length, (index) {
                      final opt = kSeedColors[index];
                      final selected = appState.seedColorIndex == index;
                      return ChoiceChip(
                        avatar: CircleAvatar(
                          backgroundColor: opt.color,
                          radius: 8,
                        ),
                        label: Text(opt.name),
                        selected: selected,
                        onSelected: (_) => appState.setSeedColorIndex(index),
                      );
                    }),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Card(
            elevation: 0,
            color: cs.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              children: [
                const ListTile(
                  leading: Icon(Icons.auto_stories_rounded),
                  title: Text('轻阅读 MD3'),
                  subtitle: Text('适配 autobcb/read 3.4.1 (/api/5) 后端协议'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.logout_rounded, color: cs.error),
                  title: Text(
                    '退出当前账号',
                    style: TextStyle(color: cs.error),
                  ),
                  onTap: appState.logoutCurrent,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
