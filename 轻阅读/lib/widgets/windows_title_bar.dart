import 'dart:io';
import 'package:flutter/material.dart';
import '../services/win_window_service.dart';
import '../theme/studio_theme.dart';

/// Wraps the entire Flutter app on Windows with a seamless, theme-matched
/// 34px Windows 11 custom title bar (replacing the stark-white Win32 caption bar)
/// and syncs DWM dark mode + border colors dynamically.
///
/// Automatically collapses to 0px while [WinWindowService.readerImmersiveMode]
/// is active so ReaderPage stays 100% edge-to-edge immersive.
class WindowsWindowShell extends StatefulWidget {
  final Widget child;

  const WindowsWindowShell({super.key, required this.child});

  @override
  State<WindowsWindowShell> createState() => _WindowsWindowShellState();
}

class _WindowsWindowShellState extends State<WindowsWindowShell> {
  @override
  void initState() {
    super.initState();
    if (Platform.isWindows) {
      WinWindowService.setTitleBarHidden(true);
      WinWindowService.syncWindowState();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!Platform.isWindows) return widget.child;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = StudioPalette.of(context);
    final blendedBorder = Color.alphaBlend(p.border, p.bg);

    // Keep Win11 DWM rounded border & dark mode perfectly matched to current theme.
    WinWindowService.syncAppearance(
      isDark: isDark,
      bgColor: p.bg,
      borderColor: blendedBorder,
    );

    return ValueListenableBuilder<bool>(
      valueListenable: WinWindowService.readerImmersiveMode,
      builder: (_, immersive, __) {
        if (immersive) {
          return widget.child;
        }
        return Material(
          color: p.bg,
          child: Column(
            children: [
              _SeamlessWindowsTitleBar(palette: p),
              Expanded(child: widget.child),
            ],
          ),
        );
      },
    );
  }
}

class _SeamlessWindowsTitleBar extends StatelessWidget {
  final StudioPalette palette;

  const _SeamlessWindowsTitleBar({required this.palette});

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final fg = p.ink2;

    return Container(
      height: 34,
      color: p.bg,
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: (_) => WinWindowService.startDragging(),
              onDoubleTap: WinWindowService.toggleMaximize,
              child: Padding(
                padding: const EdgeInsets.only(left: 14),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: Image.asset(
                        'assets/icon/app_icon.png',
                        width: 16,
                        height: 16,
                        fit: BoxFit.cover,
                        filterQuality: FilterQuality.high,
                        errorBuilder: (_, __, ___) => Icon(
                          Icons.auto_stories_rounded,
                          size: 15,
                          color: p.accent,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '轻阅读',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: fg,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          _Win11CaptionButton(
            tooltip: '最小化',
            type: _Win11CaptionType.minimize,
            fg: p.ink2,
            hoverBg: p.ink.withValues(alpha: 0.08),
            onPressed: WinWindowService.minimize,
          ),
          ValueListenableBuilder<bool>(
            valueListenable: WinWindowService.isMaximized,
            builder: (_, maximized, __) {
              return _Win11CaptionButton(
                tooltip: maximized ? '向下还原' : '最大化',
                type: maximized
                    ? _Win11CaptionType.restore
                    : _Win11CaptionType.maximize,
                fg: p.ink2,
                hoverBg: p.ink.withValues(alpha: 0.08),
                onPressed: WinWindowService.toggleMaximize,
              );
            },
          ),
          _Win11CaptionButton(
            tooltip: '关闭',
            type: _Win11CaptionType.close,
            fg: p.ink2,
            hoverBg: const Color(0xFFE81123),
            hoverFg: Colors.white,
            onPressed: WinWindowService.close,
          ),
        ],
      ),
    );
  }
}

enum _Win11CaptionType { minimize, maximize, restore, close }

class _Win11CaptionButton extends StatefulWidget {
  final String tooltip;
  final _Win11CaptionType type;
  final Color fg;
  final Color hoverBg;
  final Color? hoverFg;
  final VoidCallback onPressed;

  const _Win11CaptionButton({
    required this.tooltip,
    required this.type,
    required this.fg,
    required this.hoverBg,
    this.hoverFg,
    required this.onPressed,
  });

  @override
  State<_Win11CaptionButton> createState() => _Win11CaptionButtonState();
}

class _Win11CaptionButtonState extends State<_Win11CaptionButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final active = _hovered || _pressed;
    final iconColor = active ? (widget.hoverFg ?? widget.fg) : widget.fg;
    final bgColor = _pressed
        ? (widget.hoverBg.a >= 0.5
            ? widget.hoverBg.withValues(alpha: 0.82)
            : widget.hoverBg
                .withValues(alpha: (widget.hoverBg.a * 1.75).clamp(0.0, 1.0)))
        : (_hovered ? widget.hoverBg : Colors.transparent);

    // Note: WindowsWindowShell sits inside MaterialApp.builder (above Navigator
    // and its Overlay), so NEVER wrap caption buttons in Flutter's Tooltip
    // widget here—triggering Tooltip throws "No Overlay widget found" and
    // replaces the close button with a full-width grey ErrorWidget in release.
    return Semantics(
      label: widget.tooltip,
      button: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onPressed,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            width: 46,
            height: 34,
            color: bgColor,
            alignment: Alignment.center,
            child: CustomPaint(
              size: const Size(10, 10),
              painter: _Win11GlyphPainter(
                type: widget.type,
                color: iconColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Win11GlyphPainter extends CustomPainter {
  final _Win11CaptionType type;
  final Color color;

  const _Win11GlyphPainter({required this.type, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.1
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.square;

    switch (type) {
      case _Win11CaptionType.minimize:
        canvas.drawLine(
          Offset(0, size.height * 0.5),
          Offset(size.width, size.height * 0.5),
          paint,
        );
      case _Win11CaptionType.maximize:
        canvas.drawRect(
          Rect.fromLTWH(0.5, 0.5, size.width - 1, size.height - 1),
          paint,
        );
      case _Win11CaptionType.restore:
        // Front square
        canvas.drawRect(
          Rect.fromLTWH(0.5, 2.5, size.width - 3, size.height - 3),
          paint,
        );
        // Back square top & right edges
        final path = Path()
          ..moveTo(2.5, 2.5)
          ..lineTo(2.5, 0.5)
          ..lineTo(size.width - 0.5, 0.5)
          ..lineTo(size.width - 0.5, size.height - 2.5)
          ..lineTo(size.width - 2.5, size.height - 2.5);
        canvas.drawPath(path, paint);
      case _Win11CaptionType.close:
        paint.strokeCap = StrokeCap.round;
        canvas.drawLine(const Offset(0.5, 0.5), Offset(size.width - 0.5, size.height - 0.5), paint);
        canvas.drawLine(Offset(size.width - 0.5, 0.5), Offset(0.5, size.height - 0.5), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _Win11GlyphPainter oldDelegate) =>
      oldDelegate.type != type || oldDelegate.color != color;
}
