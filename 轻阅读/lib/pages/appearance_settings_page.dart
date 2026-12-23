import 'package:flutter/material.dart';
import '../services/display_rate_service.dart';
import '../state/app_state.dart';

class AppearanceSettingsPage extends StatefulWidget {
  final AppState appState;

  const AppearanceSettingsPage({super.key, required this.appState});

  @override
  State<AppearanceSettingsPage> createState() => _AppearanceSettingsPageState();
}

class _AppearanceSettingsPageState extends State<AppearanceSettingsPage> {
  late double _hue;
  late double _sat;
  late double _light;
  late TextEditingController _hexCtrl;

  @override
  void initState() {
    super.initState();
    _syncFromColor(widget.appState.seedColor);
  }

  void _syncFromColor(Color color) {
    final hsl = HSLColor.fromColor(color);
    _hue = hsl.hue;
    _sat = hsl.saturation;
    _light = hsl.lightness.clamp(0.18, 0.78);
    _hexCtrl = TextEditingController(text: _toHex(color));
  }

  @override
  void dispose() {
    _hexCtrl.dispose();
    super.dispose();
  }

  String _toHex(Color c) {
    final v = c.toARGB32() & 0x00FFFFFF;
    return '#${v.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  void _applyHsl() {
    final color = HSLColor.fromAHSL(1.0, _hue, _sat, _light).toColor();
    _hexCtrl.text = _toHex(color);
    widget.appState.setCustomSeedColor(color);
  }

  void _applyHex(String raw) {
    final cleaned = raw.trim().replaceAll('#', '');
    if (cleaned.length != 6) return;
    final parsed = int.tryParse('FF$cleaned', radix: 16);
    if (parsed == null) return;
    final color = Color(parsed);
    final hsl = HSLColor.fromColor(color);
    setState(() {
      _hue = hsl.hue;
      _sat = hsl.saturation;
      _light = hsl.lightness.clamp(0.15, 0.85);
    });
    widget.appState.setCustomSeedColor(color);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.appState,
      builder: (context, _) {
        final cs = Theme.of(context).colorScheme;
        final state = widget.appState;

        return Scaffold(
          appBar: AppBar(
            title: const Text('外观与显示'),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              // 智能可变刷新率控制卡 (VRR / 120Hz 高刷 / 阅读省电降档)
              AnimatedBuilder(
                animation: DisplayRateService.instance,
                builder: (context, _) {
                  final dr = DisplayRateService.instance;
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.speed_rounded, color: cs.primary, size: 20),
                              const SizedBox(width: 8),
                              const Expanded(
                                child: Text(
                                  '屏幕可变刷新率 (高刷节能)',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                              if (dr.maxHz > 60)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: cs.primaryContainer,
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    '最高 ${dr.maxHz.round()}Hz',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: cs.onPrimaryContainer,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            dr.capabilitySummary,
                            style: TextStyle(
                              fontSize: 12,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: SegmentedButton<RefreshRateMode>(
                              showSelectedIcon: false,
                              segments: const [
                                ButtonSegment(
                                  value: RefreshRateMode.adaptive,
                                  label: Text('智能可变'),
                                ),
                                ButtonSegment(
                                  value: RefreshRateMode.alwaysHigh,
                                  label: Text('始终高刷'),
                                ),
                                ButtonSegment(
                                  value: RefreshRateMode.system,
                                  label: Text('跟随系统'),
                                ),
                              ],
                              selected: {dr.mode},
                              onSelectionChanged: (set) {
                                dr.setMode(set.first);
                              },
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            dr.mode.description,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 16),
              // Live MD3 palette preview card
              Card(
                elevation: 0,
                color: cs.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22),
                  side: BorderSide(color: cs.outlineVariant),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Material Design 3 实时调色盘',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          _PaletteSwatch('主色', cs.primary, cs.onPrimary),
                          const SizedBox(width: 8),
                          _PaletteSwatch(
                            '主容器',
                            cs.primaryContainer,
                            cs.onPrimaryContainer,
                          ),
                          const SizedBox(width: 8),
                          _PaletteSwatch('辅色', cs.secondary, cs.onSecondary),
                          const SizedBox(width: 8),
                          _PaletteSwatch('点缀', cs.tertiary, cs.onTertiary),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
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
                      const Text(
                        '深浅色模式',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 12),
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
                          selected: {state.themeMode},
                          onSelectionChanged: (set) {
                            state.setThemeMode(set.first);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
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
                      const Text(
                        '精选 MD3 预设主题色',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: List.generate(kSeedColors.length, (index) {
                          final opt = kSeedColors[index];
                          final selected = !state.useCustomSeedColor &&
                              state.seedColorIndex == index;
                          return ChoiceChip(
                            avatar: CircleAvatar(
                              backgroundColor: opt.color,
                              radius: 9,
                            ),
                            label: Text(opt.name),
                            selected: selected,
                            onSelected: (_) {
                              state.setPresetSeedColor(index);
                              final hsl = HSLColor.fromColor(opt.color);
                              setState(() {
                                _hue = hsl.hue;
                                _sat = hsl.saturation;
                                _light = hsl.lightness.clamp(0.18, 0.78);
                                _hexCtrl.text = _toHex(opt.color);
                              });
                            },
                          );
                        }),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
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
                        children: [
                          const Expanded(
                            child: Text(
                              '自定义主题种子色',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                          if (state.useCustomSeedColor)
                            Chip(
                              visualDensity: VisualDensity.compact,
                              label: const Text('使用中', style: TextStyle(fontSize: 11)),
                              backgroundColor: cs.primaryContainer,
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: state.seedColor,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: cs.outlineVariant),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _hexCtrl,
                              decoration: const InputDecoration(
                                labelText: '十六进制色值 (HEX)',
                                hintText: '#3F51B5',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                              onSubmitted: _applyHex,
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            onPressed: () => _applyHex(_hexCtrl.text),
                            child: const Text('应用'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      _SliderRow(
                        label: '色相',
                        value: _hue,
                        min: 0,
                        max: 360,
                        display: '${_hue.round()}°',
                        onChanged: (v) {
                          setState(() => _hue = v);
                          _applyHsl();
                        },
                      ),
                      _SliderRow(
                        label: '饱和',
                        value: _sat,
                        min: 0.05,
                        max: 1.0,
                        display: '${(_sat * 100).round()}%',
                        onChanged: (v) {
                          setState(() => _sat = v);
                          _applyHsl();
                        },
                      ),
                      _SliderRow(
                        label: '明度',
                        value: _light,
                        min: 0.18,
                        max: 0.78,
                        display: '${(_light * 100).round()}%',
                        onChanged: (v) {
                          setState(() => _light = v);
                          _applyHsl();
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PaletteSwatch extends StatelessWidget {
  final String label;
  final Color bg;
  final Color fg;

  const _PaletteSwatch(this.label, this.bg, this.fg);

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        height: 44,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: fg,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final String display;
  final ValueChanged<double> onChanged;

  const _SliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.display,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(width: 40, child: Text(label)),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 44,
          child: Text(display, textAlign: TextAlign.end),
        ),
      ],
    );
  }
}
