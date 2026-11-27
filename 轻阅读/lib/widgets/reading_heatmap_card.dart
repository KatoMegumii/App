import 'package:flutter/material.dart';
import '../state/app_state.dart';

class ReadingHeatmapCard extends StatefulWidget {
  final AppState appState;
  final VoidCallback? onViewDetail;

  const ReadingHeatmapCard({
    super.key,
    required this.appState,
    this.onViewDetail,
  });

  @override
  State<ReadingHeatmapCard> createState() => _ReadingHeatmapCardState();
}

class _ReadingHeatmapCardState extends State<ReadingHeatmapCard> {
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
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final todayKey = _dayKey(today);
    final todaySeconds = daily[todayKey] ?? 0;
    final streak = _computeStreak(daily);

    final daysUntilSunday = DateTime.sunday - today.weekday;
    final endSunday = today.add(Duration(days: daysUntilSunday));
    const totalWeeks = 16;
    final startMonday =
        endSunday.subtract(const Duration(days: totalWeeks * 7 - 1));

    final selectedKey = _selectedDayKey ?? todayKey;
    final selectedSeconds = daily[selectedKey] ?? 0;

    return Card(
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
              children: [
                const Icon(Icons.local_fire_department_outlined, size: 20),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    '阅读统计与热力图',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
                if (widget.onViewDetail != null)
                  TextButton(
                    onPressed: widget.onViewDetail,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    child: Text('书籍明细 (${stats.length})'),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
              decoration: BoxDecoration(
                color: cs.primaryContainer.withValues(alpha: 0.42),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _MetricItem('累计阅读', _formatDuration(totalSeconds)),
                  _MetricItem('今日阅读', _formatDuration(todaySeconds)),
                  _MetricItem('连续打卡', '$streak 天'),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '近 16 周阅读热力图',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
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
            const SizedBox(height: 10),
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
                            width: 14,
                            height: 14,
                            margin: const EdgeInsets.only(bottom: 4),
                            decoration: BoxDecoration(
                              color: isFuture
                                  ? Colors.transparent
                                  : _heatColor(secs, cs),
                              borderRadius: BorderRadius.circular(3.5),
                              border: isSelected
                                  ? Border.all(color: cs.onSurface, width: 1.5)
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
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text('少',
                    style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                const SizedBox(width: 6),
                for (final sample in [0, 600, 1800, 3600, 6000])
                  Container(
                    width: 11,
                    height: 11,
                    margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      color: _heatColor(sample, cs),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                Text('多',
                    style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricItem extends StatelessWidget {
  final String label;
  final String value;

  const _MetricItem(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        Text(
          value,
          style: Theme.of(context)
              .textTheme
              .titleSmall
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
      ],
    );
  }
}
