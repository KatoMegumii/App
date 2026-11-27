import 'package:flutter/material.dart';
import '../state/app_state.dart';

class ReadingStatsPage extends StatefulWidget {
  final AppState appState;

  const ReadingStatsPage({super.key, required this.appState});

  @override
  State<ReadingStatsPage> createState() => _ReadingStatsPageState();
}

class _ReadingStatsPageState extends State<ReadingStatsPage> {
  String? _selectedDayKey;

  String _dayKey(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  String _formatDuration(int seconds) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    if (h > 0) return '$h 小时 $m 分';
    if (m > 0) return '$m 分钟';
    return '$seconds 秒';
  }

  String _formatDate(int millis) {
    final dt = DateTime.fromMillisecondsSinceEpoch(millis);
    final mm = dt.month.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mi = dt.minute.toString().padLeft(2, '0');
    return '${dt.year}-$mm-$dd $hh:$mi';
  }

  int _computeStreak(Map<String, int> daily) {
    var streak = 0;
    var cursor = DateTime.now();
    for (var i = 0; i < 365; i++) {
      final k = _dayKey(cursor);
      if ((daily[k] ?? 0) > 0) {
        streak++;
        cursor = cursor.subtract(const Duration(days: 1));
      } else {
        if (i == 0) {
          cursor = cursor.subtract(const Duration(days: 1));
          continue;
        }
        break;
      }
    }
    return streak;
  }

  Color _heatColor(int seconds, ColorScheme cs) {
    if (seconds <= 0) return cs.surfaceContainerHighest;
    final mins = seconds / 60.0;
    if (mins < 15) return cs.primary.withValues(alpha: 0.25);
    if (mins < 45) return cs.primary.withValues(alpha: 0.50);
    if (mins < 90) return cs.primary.withValues(alpha: 0.75);
    return cs.primary;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final stats = widget.appState.readingStats;
    final daily = widget.appState.dailyReadSeconds;
    final totalSeconds =
        stats.fold<int>(0, (sum, item) => sum + item.readSeconds);
    final todayKey = _dayKey(DateTime.now());
    final todaySeconds = daily[todayKey] ?? 0;
    final streak = _computeStreak(daily);

    // Build 16-week (112-day) heatmap grid ending on current week's Sunday
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final daysUntilSunday = DateTime.sunday - today.weekday;
    final endSunday = today.add(Duration(days: daysUntilSunday));
    const totalWeeks = 16;
    final startMonday = endSunday.subtract(const Duration(days: totalWeeks * 7 - 1));

    final selectedKey = _selectedDayKey ?? todayKey;
    final selectedSeconds = daily[selectedKey] ?? 0;

    return Scaffold(
      appBar: AppBar(title: const Text('阅读统计与热力图')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            elevation: 0,
            color: cs.primaryContainer.withValues(alpha: 0.5),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
            ),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _StatMetric(
                    label: '累计阅读',
                    value: _formatDuration(totalSeconds),
                  ),
                  _StatMetric(
                    label: '今日阅读',
                    value: _formatDuration(todaySeconds),
                  ),
                  _StatMetric(
                    label: '连续阅读',
                    value: '$streak 天',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          // GitHub-style reading heatmap
          Card(
            elevation: 0,
            color: cs.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        '阅读热力图（近 16 周）',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        '$selectedKey · ${_formatDuration(selectedSeconds)}',
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    reverse: true,
                    child: Row(
                      children: List.generate(totalWeeks, (weekIdx) {
                        return Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: Column(
                            children: List.generate(7, (dayIdx) {
                              final date = startMonday.add(
                                Duration(days: weekIdx * 7 + dayIdx),
                              );
                              final key = _dayKey(date);
                              final isFuture = date.isAfter(today);
                              final secs = isFuture ? 0 : (daily[key] ?? 0);
                              final isSelected = key == selectedKey;

                              return GestureDetector(
                                onTap: isFuture
                                    ? null
                                    : () => setState(() => _selectedDayKey = key),
                                child: Container(
                                  width: 15,
                                  height: 15,
                                  margin: const EdgeInsets.only(bottom: 4),
                                  decoration: BoxDecoration(
                                    color: isFuture
                                        ? Colors.transparent
                                        : _heatColor(secs, cs),
                                    borderRadius: BorderRadius.circular(4),
                                    border: isSelected
                                        ? Border.all(
                                            color: cs.onSurface,
                                            width: 1.5,
                                          )
                                        : null,
                                  ),
                                ),
                              );
                            }),
                          ),
                        );
                      }),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text(
                        '少',
                        style:
                            TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                      ),
                      const SizedBox(width: 6),
                      for (final sample in [0, 600, 1800, 3600, 6000])
                        Container(
                          width: 12,
                          height: 12,
                          margin: const EdgeInsets.only(right: 4),
                          decoration: BoxDecoration(
                            color: _heatColor(sample, cs),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      Text(
                        '多',
                        style:
                            TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '书籍阅读时长 (${stats.length} 本)',
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          if (stats.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 40),
              child: Center(
                child: Text(
                  '还没有阅读记录，快去书架读一章吧',
                  style: TextStyle(color: cs.onSurfaceVariant),
                ),
              ),
            )
          else
            ...stats.map((item) {
              return Card(
                elevation: 0,
                color: cs.surfaceContainerLow,
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: cs.secondaryContainer,
                    foregroundColor: cs.onSecondaryContainer,
                    child: const Icon(Icons.history_edu_rounded),
                  ),
                  title: Text(
                    item.bookName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '最近阅读: ${_formatDate(item.lastReadAt)}',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                  trailing: Text(
                    _formatDuration(item.readSeconds),
                    style: TextStyle(
                      color: cs.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _StatMetric extends StatelessWidget {
  final String label;
  final String value;

  const _StatMetric({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        Text(
          value,
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
        ),
      ],
    );
  }
}
