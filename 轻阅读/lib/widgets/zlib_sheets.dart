import 'dart:async';
import 'package:flutter/material.dart';
import '../models/zlib_models.dart';
import '../pages/reader_page.dart';
import '../pages/zlib_book_detail_page.dart';
import '../services/zlib_domain_policy.dart';
import '../state/app_state.dart';
import '../theme/studio_theme.dart';
import 'book_cover.dart';

/// Account & login manager bottom sheet (email/password + Cookie import + multi-account + quota).
Future<void> showZlibAccountSheet(BuildContext context, AppState appState) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _ZlibAccountSheet(appState: appState),
  );
}

class _ZlibAccountSheet extends StatefulWidget {
  final AppState appState;

  const _ZlibAccountSheet({required this.appState});

  @override
  State<_ZlibAccountSheet> createState() => _ZlibAccountSheetState();
}

class _ZlibAccountSheetState extends State<_ZlibAccountSheet> {
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _cookieCtrl = TextEditingController();
  final _folderCtrl = TextEditingController();

  bool _cookieMode = false;
  bool _submitting = false;
  bool _showLoginForm = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _folderCtrl.text = widget.appState.zlib.nasTargetFolder;
    _showLoginForm = !widget.appState.zlib.isLoggedIn;
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _cookieCtrl.dispose();
    _folderCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitLogin() async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      if (_cookieMode) {
        await widget.appState.zlib.loginWithCookie(_cookieCtrl.text);
        _cookieCtrl.clear();
      } else {
        final email = _emailCtrl.text.trim();
        final pass = _passCtrl.text;
        if (email.isEmpty || pass.isEmpty) {
          throw const ZlibApiException('请输入邮箱和密码');
        }
        await widget.appState.zlib.loginWithPassword(
          email: email,
          password: pass,
        );
        _passCtrl.clear();
      }
      if (!mounted) return;
      setState(() {
        _showLoginForm = false;
        _submitting = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Z-Library 账号已登录')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final zlib = widget.appState.zlib;

    return AnimatedBuilder(
      animation: zlib,
      builder: (context, _) {
        final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
        final session = zlib.currentSession;

        return Padding(
          padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.85,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.account_circle_outlined, color: p.accent),
                      const SizedBox(width: 8),
                      Text(
                        'Z-Library 账号与配额',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: p.ink,
                        ),
                      ),
                      const Spacer(),
                      if (zlib.isLoggedIn)
                        TextButton.icon(
                          onPressed: () {
                            setState(() {
                              _showLoginForm = !_showLoginForm;
                              _error = null;
                            });
                          },
                          icon: Icon(
                            _showLoginForm
                                ? Icons.close_rounded
                                : Icons.person_add_alt_1_outlined,
                            size: 16,
                          ),
                          label: Text(_showLoginForm ? '收起' : '添加账号'),
                        ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '当前镜像：${zlib.activeHost} · 仅保存会话凭据，绝不保存密码',
                    style: TextStyle(fontSize: 12, color: p.ink3),
                  ),
                  const SizedBox(height: 12),
                  if (zlib.accounts.isNotEmpty) ...[
                    ...zlib.accounts.map((acc) {
                      final isActive =
                          acc.remixUserId == session?.remixUserId;
                      final rem = acc.dailyRemaining;
                      final limit = acc.downloadsLimit;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: isActive ? p.accentSoft.withValues(alpha: 0.45) : p.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isActive ? p.accent : p.border,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 17,
                                  backgroundColor: p.accentSoft,
                                  foregroundColor: p.accent,
                                  child: Text(
                                    acc.displayName.isEmpty
                                        ? 'Z'
                                        : acc.displayName
                                            .substring(0, 1)
                                            .toUpperCase(),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              acc.displayName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w700,
                                                color: p.ink,
                                              ),
                                            ),
                                          ),
                                          if (acc.isPremium == true) ...[
                                            const SizedBox(width: 6),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 6,
                                                vertical: 1,
                                              ),
                                              decoration: BoxDecoration(
                                                color: Colors.amber
                                                    .withValues(alpha: 0.2),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: const Text(
                                                'Premium',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                  color: Colors.amber,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                      Text(
                                        acc.quotaKnown
                                            ? '今日剩余额度：$rem / $limit 本'
                                            : 'UID ${acc.remixUserId} · 点击刷新查看配额',
                                        style: TextStyle(
                                            fontSize: 12, color: p.ink2),
                                      ),
                                    ],
                                  ),
                                ),
                                if (!isActive)
                                  TextButton(
                                    onPressed: () =>
                                        zlib.switchAccount(acc.remixUserId),
                                    child: const Text('切换'),
                                  )
                                else
                                  IconButton(
                                    tooltip: '刷新配额',
                                    icon: const Icon(Icons.refresh_rounded,
                                        size: 19),
                                    onPressed: () =>
                                        zlib.refreshCurrentProfile(),
                                  ),
                                IconButton(
                                  tooltip: '退出该账号',
                                  icon: Icon(Icons.logout_rounded,
                                      size: 18, color: p.danger),
                                  onPressed: () =>
                                      zlib.removeAccount(acc.remixUserId),
                                ),
                              ],
                            ),
                            if (acc.quotaKnown && (limit ?? 0) > 0) ...[
                              const SizedBox(height: 8),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(99),
                                child: LinearProgressIndicator(
                                  minHeight: 5,
                                  value: ((rem ?? 0) / limit!).clamp(0.0, 1.0),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    }),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(context);
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => ZlibCloudCollectionPage(
                                    appState: widget.appState,
                                    initialTab: 0,
                                  ),
                                ),
                              );
                            },
                            icon: const Icon(Icons.favorite_outline_rounded,
                                size: 17),
                            label: const Text('云端收藏'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(context);
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => ZlibCloudCollectionPage(
                                    appState: widget.appState,
                                    initialTab: 1,
                                  ),
                                ),
                              );
                            },
                            icon: const Icon(Icons.history_rounded, size: 17),
                            label: const Text('云端下载记录'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (_showLoginForm) ...[
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(
                          value: false,
                          icon: Icon(Icons.email_outlined, size: 16),
                          label: Text('邮箱密码登录'),
                        ),
                        ButtonSegment(
                          value: true,
                          icon: Icon(Icons.cookie_outlined, size: 16),
                          label: Text('Cookie 导入'),
                        ),
                      ],
                      selected: {_cookieMode},
                      onSelectionChanged: (set) {
                        setState(() {
                          _cookieMode = set.first;
                          _error = null;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    if (!_cookieMode) ...[
                      TextField(
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Z-Library 邮箱',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _passCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: '密码（仅登录验证，不落盘）',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onSubmitted: (_) => _submitLogin(),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '提示：部分账号若遇「Authorization failed」，可切到上方「Cookie 导入」粘贴浏览器 Cookie。',
                        style: TextStyle(fontSize: 11.5, color: p.ink3),
                      ),
                    ] else ...[
                      TextField(
                        controller: _cookieCtrl,
                        maxLines: 4,
                        decoration: const InputDecoration(
                          labelText: '粘贴 Cookie（支持原始 Header / JSON / cookies.txt）',
                          hintText:
                              'remix_userid=123456; remix_userkey=abcdef...',
                          border: OutlineInputBorder(),
                          alignLabelWithHint: true,
                        ),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: p.danger.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          _error!,
                          style: TextStyle(fontSize: 12.5, color: p.danger),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _submitting ? null : _submitLogin,
                      child: _submitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(_cookieMode ? '验证并导入 Cookie' : '登录 Z-Library'),
                    ),
                    const SizedBox(height: 14),
                  ],
                  const Divider(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _folderCtrl,
                          decoration: const InputDecoration(
                            labelText: '下载自动存入 NAS 目录',
                            hintText: '例如：Z-Library',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        onPressed: () async {
                          await zlib.setNasTargetFolder(_folderCtrl.text);
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                  '已设置 NAS 书城目录为「${zlib.nasTargetFolder}」'),
                            ),
                          );
                        },
                        child: const Text('保存'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Mirror & domain health manager bottom sheet (34 official + 32 community + custom).
Future<void> showZlibMirrorSheet(BuildContext context, AppState appState) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _ZlibMirrorSheet(appState: appState),
  );
}

class _ZlibMirrorSheet extends StatefulWidget {
  final AppState appState;

  const _ZlibMirrorSheet({required this.appState});

  @override
  State<_ZlibMirrorSheet> createState() => _ZlibMirrorSheetState();
}

class _ZlibMirrorSheetState extends State<_ZlibMirrorSheet> {
  int _groupIndex = 0; // 0: official, 1: community, 2: subscribe & custom
  final _customCtrl = TextEditingController();
  final _subUrlCtrl = TextEditingController();
  String? _customError;

  @override
  void initState() {
    super.initState();
    _subUrlCtrl.text = widget.appState.zlib.mirrorSubscriptionUrl;
  }

  @override
  void dispose() {
    _customCtrl.dispose();
    _subUrlCtrl.dispose();
    super.dispose();
  }

  List<String> _sortedHosts(List<String> raw) {
    final checks = widget.appState.zlib.domainChecks;
    final list = List<String>.from(raw);
    list.sort((a, b) {
      final ca = checks[a];
      final cb = checks[b];
      final ha = ca?.isHealthy == true ? 0 : 1;
      final hb = cb?.isHealthy == true ? 0 : 1;
      if (ha != hb) return ha.compareTo(hb);
      if (ha == 0) {
        return (ca?.latencyMs ?? 99999).compareTo(cb?.latencyMs ?? 99999);
      }
      return 0;
    });
    return list;
  }

  Future<void> _syncSubscription() async {
    final zlib = widget.appState.zlib;
    try {
      final count = await zlib.syncMirrorSubscription(_subUrlCtrl.text);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已同步远程镜像池，共导入 $count 个域名')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('同步失败：$e')),
      );
    }
  }

  Widget _buildHostCard({
    required StudioPalette p,
    required String host,
    String? badgeText,
    Color? badgeColor,
    bool allowDelete = false,
  }) {
    final zlib = widget.appState.zlib;
    final check = zlib.domainChecks[host];
    final selected = host == zlib.activeHost;
    final statusColor = switch (check?.status) {
      ZlibDomainStatus.healthy => p.sage,
      ZlibDomainStatus.diamwall || ZlibDomainStatus.challenged => Colors.orange,
      ZlibDomainStatus.probing => p.accent,
      null || ZlibDomainStatus.unknown => p.ink3,
      _ => p.danger,
    };
    final statusText = check == null
        ? '未检测'
        : (check.isHealthy
            ? '可用 · ${check.latencyMs ?? 0}ms${check.detail.isNotEmpty ? ' (${check.detail})' : ''}'
            : '${check.status.label}${check.detail.isNotEmpty ? ' · ${check.detail}' : ''}');

    return Material(
      color: selected ? p.accentSoft.withValues(alpha: 0.4) : p.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          await zlib.selectMirror(host, lockManual: false);
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('已切换到镜像 $host'),
              duration: const Duration(milliseconds: 1200),
            ),
          );
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? p.accent : p.border),
          ),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: statusColor,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            host,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight:
                                  selected ? FontWeight.w700 : FontWeight.w500,
                              color: p.ink,
                            ),
                          ),
                        ),
                        if (badgeText != null) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: (badgeColor ?? p.accent)
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              badgeText,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: badgeColor ?? p.accent,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      statusText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: statusColor),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '单独体检',
                icon: const Icon(Icons.network_check_rounded, size: 18),
                onPressed: () => zlib.probeSingleMirror(host),
              ),
              if (allowDelete)
                IconButton(
                  tooltip: '删除',
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: p.danger,
                  ),
                  onPressed: () => zlib.removeCustomMirror(host),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDiscoveredCard(StudioPalette p, String host) {
    final zlib = widget.appState.zlib;
    final check = zlib.domainChecks[host];
    final statusText = check == null
        ? '未体检 · 采纳前不会发送账号凭据'
        : (check.isHealthy
            ? '可用 · ${check.latencyMs ?? 0}ms'
            : '${check.status.label}${check.detail.isNotEmpty ? ' · ${check.detail}' : ''}');

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: p.surfaceSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          Icon(Icons.explore_outlined, size: 17, color: p.accent),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  host,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
                Text(
                  statusText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: check?.isHealthy == true ? p.sage : p.ink3,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '匿名体检',
            icon: const Icon(Icons.network_check_rounded, size: 17),
            onPressed: () => zlib.probeSingleMirror(host, allowUnlisted: true),
          ),
          TextButton(
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            onPressed: () => zlib.adoptDiscoveredHost(host, switchNow: true),
            child: const Text('采纳', style: TextStyle(fontSize: 12)),
          ),
          IconButton(
            tooltip: '忽略',
            icon: Icon(Icons.close_rounded, size: 16, color: p.ink3),
            onPressed: () => zlib.dismissDiscoveredHost(host),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final zlib = widget.appState.zlib;

    return AnimatedBuilder(
      animation: zlib,
      builder: (context, _) {
        final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
        final extraCount = zlib.personalHosts.length +
            zlib.subscribedHosts.length +
            zlib.customHosts.length +
            zlib.discoveredHosts.length;

        return SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.86,
          child: Padding(
            padding: EdgeInsets.fromLTRB(18, 14, 18, 16 + bottomInset),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.dns_outlined, color: p.accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '镜像域名与热更新',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: p.ink,
                            ),
                          ),
                          Text(
                            '当前：${zlib.activeHost}${zlib.isActiveHostPersonal ? '（专属）' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11.5, color: p.ink3),
                          ),
                        ],
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: zlib.probingDomains
                          ? null
                          : () async {
                              final best = await zlib.probeAllMirrors(
                                switchToFastest: true,
                              );
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    best != null
                                        ? '已优选最快镜像：${best.host} (${best.latencyMs}ms)'
                                        : '未检测到直连可用镜像，可尝试「订阅/自定义」拉取远程列表',
                                  ),
                                ),
                              );
                            },
                      icon: zlib.probingDomains
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.speed_rounded, size: 17),
                      label: Text(zlib.probingDomains ? '体检中' : '一键测速'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text(
                    '启动与请求故障时自动无感换镜',
                    style:
                        TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
                  ),
                  subtitle: Text(
                    '镜像超时或拦截时自动切下一个可用域重试，优先账号专属域名',
                    style: TextStyle(fontSize: 11.5, color: p.ink3),
                  ),
                  value: zlib.autoSwitchMirror,
                  onChanged: (v) => zlib.setAutoSwitchMirror(v),
                ),
                const SizedBox(height: 6),
                SegmentedButton<int>(
                  segments: [
                    const ButtonSegment(value: 0, label: Text('官方 (34)')),
                    const ButtonSegment(value: 1, label: Text('社区 (32)')),
                    ButtonSegment(
                      value: 2,
                      label: Text(
                        extraCount > 0 ? '订阅/自定 ($extraCount)' : '订阅/自定',
                      ),
                    ),
                  ],
                  selected: {_groupIndex},
                  onSelectionChanged: (s) =>
                      setState(() => _groupIndex = s.first),
                ),
                const SizedBox(height: 10),
                if (_groupIndex == 0 || _groupIndex == 1)
                  Expanded(
                    child: ListView(
                      children: [
                        if (_groupIndex == 0 &&
                            zlib.personalHosts.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              '当前账号专属私人域名（最稳定）',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: p.sage,
                              ),
                            ),
                          ),
                          ..._sortedHosts(zlib.personalHosts).map(
                            (h) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: _buildHostCard(
                                p: p,
                                host: h,
                                badgeText: '账号专属',
                                badgeColor: p.sage,
                              ),
                            ),
                          ),
                          const Divider(height: 18),
                        ],
                        ..._sortedHosts(
                          _groupIndex == 0
                              ? ZlibDomainPolicy.defaultProbeHosts
                              : ZlibDomainPolicy.communityMirrorHosts,
                        ).map(
                          (h) => Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: _buildHostCard(p: p, host: h),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Expanded(
                    child: ListView(
                      children: [
                        // 1. Remote Mirror Subscription
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: p.surface,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(color: p.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.cloud_sync_outlined,
                                      size: 17, color: p.accent),
                                  const SizedBox(width: 6),
                                  Text(
                                    '远程镜像订阅（免重装 App 热更新）',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: p.ink,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '支持 JSON 数组/对象或纯文本逐行域名；可指向你 GitHub 仓库的 zlib-mirrors.json 或 NAS 文件。',
                                style: TextStyle(fontSize: 11.5, color: p.ink3),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _subUrlCtrl,
                                style: const TextStyle(fontSize: 12.5),
                                decoration: const InputDecoration(
                                  hintText:
                                      'https://raw.githubusercontent.com/.../zlib-mirrors.json',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                onChanged: (v) =>
                                    zlib.setMirrorSubscriptionUrl(v),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      zlib.subscribedHosts.isEmpty
                                          ? '尚未拉取远程列表'
                                          : '已同步 ${zlib.subscribedHosts.length} 个远程镜像',
                                      style: TextStyle(
                                          fontSize: 11.5, color: p.ink2),
                                    ),
                                  ),
                                  FilledButton.tonalIcon(
                                    onPressed: zlib.syncingSubscription
                                        ? null
                                        : _syncSubscription,
                                    icon: zlib.syncingSubscription
                                        ? const SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(Icons.sync_rounded,
                                            size: 16),
                                    label: Text(zlib.syncingSubscription
                                        ? '同步中…'
                                        : '同步最新镜像'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),

                        // 2. Manual custom mirror input
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _customCtrl,
                                decoration: InputDecoration(
                                  hintText: '手动添加 HTTPS 域名，如 new-zlib.sk',
                                  errorText: _customError,
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton(
                              onPressed: () async {
                                final err = await zlib
                                    .addCustomMirror(_customCtrl.text);
                                if (!mounted) return;
                                setState(() => _customError = err);
                                if (err == null) _customCtrl.clear();
                              },
                              child: const Text('添加'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        // 3. Account Personal Domains
                        if (zlib.personalHosts.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              '账号专属域名 (${zlib.personalHosts.length})',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: p.sage,
                              ),
                            ),
                          ),
                          ..._sortedHosts(zlib.personalHosts).map(
                            (h) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: _buildHostCard(
                                p: p,
                                host: h,
                                badgeText: '专属',
                                badgeColor: p.sage,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],

                        // 4. Newly Discovered Candidates
                        if (zlib.discoveredHosts.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              '体检新发现的候选域名 (${zlib.discoveredHosts.length})',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: p.accent,
                              ),
                            ),
                          ),
                          ...zlib.discoveredHosts
                              .map((h) => _buildDiscoveredCard(p, h)),
                          const SizedBox(height: 8),
                        ],

                        // 5. Custom Mirrors
                        if (zlib.customHosts.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              '手动添加的镜像 (${zlib.customHosts.length})',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: p.ink2,
                              ),
                            ),
                          ),
                          ..._sortedHosts(zlib.customHosts).map(
                            (h) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: _buildHostCard(
                                p: p,
                                host: h,
                                badgeText: '自定义',
                                allowDelete: true,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],

                        // 6. Remote Subscribed Mirrors
                        if (zlib.subscribedHosts.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              '远程订阅镜像 (${zlib.subscribedHosts.length})',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: p.ink2,
                              ),
                            ),
                          ),
                          ..._sortedHosts(zlib.subscribedHosts).map(
                            (h) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: _buildHostCard(
                                p: p,
                                host: h,
                                badgeText: '订阅',
                                badgeColor: p.accent,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Download queue & completed history bottom sheet with direct "Read Now" integration.
Future<void> showZlibDownloadsSheet(BuildContext context, AppState appState) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _ZlibDownloadsSheet(appState: appState),
  );
}

class _ZlibDownloadsSheet extends StatelessWidget {
  final AppState appState;

  const _ZlibDownloadsSheet({required this.appState});

  Future<void> _openInReader(BuildContext context, ZlibDownloadTask task) async {
    final path = task.nasPath;
    if (path == null || path.isEmpty) return;
    try {
      final book =
          await appState.openNasWarehouseItem(path, addToShelf: true);
      if (!context.mounted) return;
      Navigator.pop(context);
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ReaderPage(appState: appState, book: book),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('打开阅读失败：$e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final zlib = appState.zlib;

    return AnimatedBuilder(
      animation: zlib,
      builder: (context, _) {
        final tasks = zlib.downloads;
        return SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.72,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.download_for_offline_outlined, color: p.accent),
                    const SizedBox(width: 8),
                    Text(
                      '书城下载管理 (${tasks.length})',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: p.ink,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: tasks.isEmpty
                      ? Center(
                          child: Text(
                            '暂无下载任务。在书城选中图书即可一键下载并存入 NAS 书架。',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 13, color: p.ink3),
                          ),
                        )
                      : ListView.separated(
                          itemCount: tasks.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (_, idx) {
                            final t = tasks[idx];
                            final progress = t.progress;
                            return Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: p.surface,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: p.border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          t.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: p.ink,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      if (t.extension.isNotEmpty)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: p.surfaceSoft,
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            t.extension.toUpperCase(),
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              color: p.ink2,
                                            ),
                                          ),
                                        ),
                                      if (t.isActive)
                                        IconButton(
                                          tooltip: '取消',
                                          icon: const Icon(Icons.close_rounded,
                                              size: 18),
                                          onPressed: () =>
                                              zlib.cancelDownload(t.taskId),
                                        )
                                      else
                                        IconButton(
                                          tooltip: '移除记录',
                                          icon: Icon(Icons.close_rounded,
                                              size: 18, color: p.ink3),
                                          onPressed: () => zlib
                                              .removeDownloadRecord(t.taskId),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          t.error ?? t.phaseText,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: t.error != null
                                                ? p.danger
                                                : p.ink2,
                                          ),
                                        ),
                                      ),
                                      if (t.speedLabel.isNotEmpty) ...[
                                        const SizedBox(width: 8),
                                        Text(
                                          t.speedLabel,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: p.accent,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  if (t.isActive) ...[
                                    const SizedBox(height: 8),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(99),
                                      child: LinearProgressIndicator(
                                        value: progress,
                                        minHeight: 5,
                                      ),
                                    ),
                                  ],
                                  if (t.status ==
                                      ZlibDownloadStatus.completed) ...[
                                    const SizedBox(height: 8),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        if (t.nasPath != null &&
                                            t.nasPath!.isNotEmpty)
                                          FilledButton.tonalIcon(
                                            onPressed: () =>
                                                _openInReader(context, t),
                                            icon: const Icon(
                                                Icons.menu_book_rounded,
                                                size: 16),
                                            label: const Text('立即阅读'),
                                          )
                                        else if (t.localSavedPath != null)
                                          OutlinedButton.icon(
                                            onPressed: () async {
                                              final pth = await zlib
                                                  .reExportLocalFile(t);
                                              if (!context.mounted) return;
                                              if (pth != null &&
                                                  pth.isNotEmpty) {
                                                ScaffoldMessenger.of(context)
                                                    .showSnackBar(
                                                  SnackBar(
                                                    content: Text(
                                                        '已另存 ${t.savedFileName ?? ''}'),
                                                  ),
                                                );
                                              }
                                            },
                                            icon: const Icon(
                                                Icons.save_alt_rounded,
                                                size: 16),
                                            label: const Text('再次另存'),
                                          ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Advanced search filter bottom sheet (language, format, year range, exact match, sort).
Future<ZlibSearchFilter?> showZlibFilterSheet({
  required BuildContext context,
  required AppState appState,
  required ZlibSearchFilter current,
}) {
  return showModalBottomSheet<ZlibSearchFilter>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _ZlibFilterSheet(
      appState: appState,
      initial: current,
    ),
  );
}

class _ZlibFilterSheet extends StatefulWidget {
  final AppState appState;
  final ZlibSearchFilter initial;

  const _ZlibFilterSheet({
    required this.appState,
    required this.initial,
  });

  @override
  State<_ZlibFilterSheet> createState() => _ZlibFilterSheetState();
}

class _ZlibFilterSheetState extends State<_ZlibFilterSheet> {
  late Set<String> _languages;
  late Set<String> _extensions;
  late bool _exact;
  late ZlibSearchSort _sort;
  late TextEditingController _fromCtrl;
  late TextEditingController _toCtrl;
  bool _showAllLangs = false;

  @override
  void initState() {
    super.initState();
    _languages = Set<String>.from(widget.initial.languages);
    _extensions = Set<String>.from(widget.initial.extensions);
    _exact = widget.initial.exact;
    _sort = widget.initial.sort;
    _fromCtrl =
        TextEditingController(text: widget.initial.yearFrom?.toString() ?? '');
    _toCtrl =
        TextEditingController(text: widget.initial.yearTo?.toString() ?? '');
  }

  @override
  void dispose() {
    _fromCtrl.dispose();
    _toCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final options = widget.appState.zlib.filterOptions;
    final visibleLangs =
        _showAllLangs ? options.languages : options.languages.take(12).toList();
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 18 + bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.84,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.tune_rounded, color: p.accent),
                  const SizedBox(width: 8),
                  Text(
                    '书城搜索筛选',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: p.ink,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _languages.clear();
                        _extensions.clear();
                        _exact = false;
                        _sort = ZlibSearchSort.defaultOrder;
                        _fromCtrl.clear();
                        _toCtrl.clear();
                      });
                    },
                    child: const Text('重置'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '排序方式',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: p.ink2,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: ZlibSearchSort.values.map((s) {
                  return ChoiceChip(
                    label: Text(s.label, style: const TextStyle(fontSize: 12)),
                    selected: _sort == s,
                    onSelected: (_) => setState(() => _sort = s),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              Text(
                '文件格式（带 ★ 可直接存入 NAS 书架阅读）',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: p.ink2,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: options.extensions.map((ext) {
                  final sel = _extensions.contains(ext);
                  final readable = ZlibBook.isNasReadableExtension(ext);
                  return FilterChip(
                    label: Text(
                      readable ? '${ext.toUpperCase()} ★' : ext.toUpperCase(),
                      style: const TextStyle(fontSize: 12),
                    ),
                    selected: sel,
                    onSelected: (v) {
                      setState(() {
                        if (v) {
                          _extensions.add(ext);
                        } else {
                          _extensions.remove(ext);
                        }
                      });
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Text(
                    '内容语言',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: p.ink2,
                    ),
                  ),
                  const Spacer(),
                  if (options.languages.length > 12)
                    TextButton(
                      onPressed: () =>
                          setState(() => _showAllLangs = !_showAllLangs),
                      child: Text(
                        _showAllLangs
                            ? '收起'
                            : '展开全部 (${options.languages.length})',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: visibleLangs.map((lang) {
                  final sel = _languages.contains(lang.code);
                  return FilterChip(
                    label: Text(lang.name, style: const TextStyle(fontSize: 12)),
                    selected: sel,
                    onSelected: (v) {
                      setState(() {
                        if (v) {
                          _languages.add(lang.code);
                        } else {
                          _languages.remove(lang.code);
                        }
                      });
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              Text(
                '出版年份范围',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: p.ink2,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _fromCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        hintText: '起始年份，如 2015',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: Text('—'),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _toCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        hintText: '结束年份，如 2026',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('精确匹配书名 / 关键词',
                    style: TextStyle(fontSize: 13.5)),
                value: _exact,
                onChanged: (v) => setState(() => _exact = v),
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: () {
                  final from = int.tryParse(_fromCtrl.text.trim());
                  final to = int.tryParse(_toCtrl.text.trim());
                  if (from != null && to != null && from > to) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('起始年份不能大于结束年份')),
                    );
                    return;
                  }
                  Navigator.pop(
                    context,
                    ZlibSearchFilter(
                      languages: _languages,
                      extensions: _extensions,
                      yearFrom: from,
                      yearTo: to,
                      exact: _exact,
                      sort: _sort,
                    ),
                  );
                },
                child: const Text('应用筛选'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cloud Favorites & Cloud Download History page for the active Z-Library account.
class ZlibCloudCollectionPage extends StatefulWidget {
  final AppState appState;
  final int initialTab;

  const ZlibCloudCollectionPage({
    super.key,
    required this.appState,
    this.initialTab = 0,
  });

  @override
  State<ZlibCloudCollectionPage> createState() =>
      _ZlibCloudCollectionPageState();
}

class _ZlibCloudCollectionPageState extends State<ZlibCloudCollectionPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 1),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('我的 Z-Library 云端记录'),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: '云端收藏'),
            Tab(text: '云端下载记录'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _CloudBookList(appState: widget.appState, isHistory: false),
          _CloudBookList(appState: widget.appState, isHistory: true),
        ],
      ),
    );
  }
}

class _CloudBookList extends StatefulWidget {
  final AppState appState;
  final bool isHistory;

  const _CloudBookList({
    required this.appState,
    required this.isHistory,
  });

  @override
  State<_CloudBookList> createState() => _CloudBookListState();
}

class _CloudBookListState extends State<_CloudBookList>
    with AutomaticKeepAliveClientMixin {
  final List<ZlibBook> _books = [];
  bool _loading = true;
  bool _loadingMore = false;
  int _page = 1;
  bool _hasNext = false;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    final zlib = widget.appState.zlib;
    final session = zlib.currentSession;
    if (session == null || !session.isValid) {
      setState(() {
        _loading = false;
        _error = '请先登录 Z-Library 账号';
      });
      return;
    }
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
        _page = 1;
      });
    } else {
      if (_loadingMore || !_hasNext) return;
      setState(() => _loadingMore = true);
    }

    try {
      final nextPage = reset ? 1 : _page + 1;
      final res = widget.isHistory
          ? await zlib.api.downloadHistory(
              host: zlib.activeHost,
              session: session,
              page: nextPage,
              customHosts: zlib.customHostSet,
            )
          : await zlib.api.savedBooks(
              host: zlib.activeHost,
              session: session,
              page: nextPage,
              customHosts: zlib.customHostSet,
            );
      if (!mounted) return;
      setState(() {
        if (reset) _books.clear();
        _books.addAll(res.books);
        _page = res.page;
        _hasNext = res.hasNext;
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final p = StudioPalette.of(context);
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _books.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: p.ink2)),
              const SizedBox(height: 12),
              FilledButton.tonal(
                onPressed: () => _load(reset: true),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    if (_books.isEmpty) {
      return Center(
        child: Text(
          widget.isHistory ? '暂无云端下载记录' : '暂无云端收藏图书',
          style: TextStyle(color: p.ink3),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        itemCount: _books.length + (_hasNext ? 1 : 0),
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (_, idx) {
          if (idx >= _books.length) {
            if (!_loadingMore) {
              unawaited(_load());
            }
            return const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            );
          }
          final book = _books[idx];
          return Card(
            child: ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              leading: BookCover(
                imageUrl: book.coverUrl,
                title: book.title,
                author: book.authors,
                width: 44,
                height: 62,
                borderRadius: 7,
                showShadow: false,
              ),
              title: Text(
                book.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                [
                  if (book.authors.isNotEmpty) book.authors,
                  if (book.extension.isNotEmpty) book.extension.toUpperCase(),
                  if (book.displaySize.isNotEmpty) book.displaySize,
                  if (book.historyDate != null && book.historyDate!.isNotEmpty)
                    book.historyDate!,
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: p.ink2),
              ),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => ZlibBookDetailPage(
                      appState: widget.appState,
                      book: book,
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
