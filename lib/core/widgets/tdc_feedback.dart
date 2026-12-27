// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2026 TUTODECODE Association <contact@tutodecode.org>
//
// Action feedback: press scale, buttons with a confirmation state,
// toasts with a progress bar and "Annuler", light haptics on mobile.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import '../theme/tdc_icons.dart';

/// Light haptic tick, phones and tablets only.
void tdcHaptic() {
  if (kIsWeb) return;
  if (defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.android) {
    HapticFeedback.lightImpact();
  }
}

/// Scales its child to [TdcMotion.pressScale] while pressed.
class TdcPressable extends StatefulWidget {
  final Widget child;
  final bool enabled;

  const TdcPressable({super.key, required this.child, this.enabled = true});

  @override
  State<TdcPressable> createState() => _TdcPressableState();
}

class _TdcPressableState extends State<TdcPressable> {
  bool _down = false;

  void _set(bool v) {
    if (widget.enabled && _down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down ? TdcMotion.pressScale : 1,
        duration: TdcMotion.of(context, TdcMotion.fast),
        curve: TdcMotion.curve,
        child: widget.child,
      ),
    );
  }
}

enum _ActionPhase { idle, loading, done }

/// Button for an important action: icon + verb label, then
/// loading, then a check with [doneLabel] for [TdcMotion.confirm].
///
/// `onPressed` may return a Future; the button shows a loading state
/// until it completes. Errors go to [onError] and reset the button.
class TdcActionButton extends StatefulWidget {
  final IconData icon;
  final String label;
  final String doneLabel;
  final FutureOr<void> Function()? onPressed;
  final void Function(Object error)? onError;
  final bool primary;

  /// False for actions whose result is the next screen (e.g. "Réessayer"):
  /// no check-mark phase.
  final bool confirm;

  const TdcActionButton({
    super.key,
    required this.icon,
    required this.label,
    this.doneLabel = 'Enregistré',
    required this.onPressed,
    this.onError,
    this.primary = false,
    this.confirm = true,
  });

  @override
  State<TdcActionButton> createState() => _TdcActionButtonState();
}

class _TdcActionButtonState extends State<TdcActionButton> {
  _ActionPhase _phase = _ActionPhase.idle;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _run() async {
    final action = widget.onPressed;
    if (action == null || _phase != _ActionPhase.idle) return;
    setState(() => _phase = _ActionPhase.loading);
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _phase = _ActionPhase.idle);
      widget.onError?.call(e);
      return;
    }
    if (!mounted) return;
    tdcHaptic();
    if (!widget.confirm) {
      setState(() => _phase = _ActionPhase.idle);
      return;
    }
    setState(() => _phase = _ActionPhase.done);
    _reset = Timer(TdcMotion.confirm, () {
      if (mounted) setState(() => _phase = _ActionPhase.idle);
    });
  }

  @override
  Widget build(BuildContext context) {
    final fg = widget.primary ? TdcColors.bg : TdcColors.textPrimary;
    final enabled = widget.onPressed != null;

    final Widget content;
    if (_phase == _ActionPhase.loading) {
      content = _row(null, widget.label, fg, 'loading');
    } else if (_phase == _ActionPhase.done) {
      content = _row(TdcIcons.done, widget.doneLabel, fg, 'done');
    } else {
      content = _row(widget.icon, widget.label, fg, 'idle');
    }

    final style = ButtonStyle(
      shape: const WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: TdcRadius.sm),
      ),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(
          horizontal: TdcSpacing.md,
          vertical: TdcSpacing.ms,
        ),
      ),
      backgroundColor: WidgetStateProperty.resolveWith((s) {
        if (!widget.primary) return Colors.transparent;
        if (s.contains(WidgetState.disabled)) return TdcColors.borderAccent;
        if (s.contains(WidgetState.hovered)) return TdcColors.accentBright;
        return TdcColors.accent;
      }),
      foregroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.disabled) ? TdcColors.textMuted : fg,
      ),
      overlayColor: WidgetStatePropertyAll(fg.withValues(alpha: 0.06)),
      side: WidgetStateProperty.resolveWith((s) {
        if (widget.primary) return BorderSide.none;
        if (s.contains(WidgetState.disabled)) {
          return const BorderSide(color: TdcColors.borderSubtle);
        }
        if (s.contains(WidgetState.focused)) return TdcBorder.focus;
        if (s.contains(WidgetState.hovered)) return TdcBorder.hover;
        return TdcBorder.idle;
      }),
    );

    return TdcPressable(
      enabled: enabled,
      child: OutlinedButton(
        style: style,
        onPressed: enabled ? _run : null,
        child: AnimatedSize(
          duration: TdcMotion.of(context, TdcMotion.fast),
          curve: TdcMotion.curve,
          child: AnimatedSwitcher(
            duration: TdcMotion.of(context, TdcMotion.fast),
            switchInCurve: TdcMotion.curve,
            child: content,
          ),
        ),
      ),
    );
  }

  Widget _row(IconData? icon, String label, Color fg, String key) {
    return Row(
      key: ValueKey(key),
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.square(
          dimension: TdcIconSize.active - 2,
          child: icon != null
              ? Icon(icon, size: TdcIconSize.active - 2)
              : Padding(
                  padding: const EdgeInsets.all(2),
                  child: CircularProgressIndicator(
                    strokeWidth: 1.5,
                    color: fg.withValues(alpha: 0.7),
                  ),
                ),
        ),
        const SizedBox(width: TdcSpacing.sm),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: TdcType.sm,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

/// Concise toast with a progress bar and an optional action
/// (usually "Annuler"). One toast at a time.
abstract class TdcToast {
  static OverlayEntry? _current;

  static void show(
    BuildContext context,
    String message, {
    IconData icon = TdcIcons.success,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
  }) {
    hide();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _TdcToastView(
        message: message,
        icon: icon,
        actionLabel: actionLabel,
        onAction: onAction,
        duration: duration ??
            (actionLabel != null ? TdcMotion.undo : TdcMotion.toast),
        onClosed: () {
          if (_current == entry) _current = null;
          if (entry.mounted) entry.remove();
        },
      ),
    );
    _current = entry;
    overlay.insert(entry);
  }

  /// Toast offering to undo [what] for [TdcMotion.undo].
  static void undoable(
    BuildContext context,
    String what, {
    required VoidCallback onUndo,
  }) {
    show(
      context,
      what,
      icon: TdcIcons.done,
      actionLabel: 'Annuler',
      onAction: onUndo,
    );
  }

  static void hide() {
    final e = _current;
    _current = null;
    if (e != null && e.mounted) e.remove();
  }
}

class _TdcToastView extends StatefulWidget {
  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Duration duration;
  final VoidCallback onClosed;

  const _TdcToastView({
    required this.message,
    required this.icon,
    required this.actionLabel,
    required this.onAction,
    required this.duration,
    required this.onClosed,
  });

  @override
  State<_TdcToastView> createState() => _TdcToastViewState();
}

class _TdcToastViewState extends State<_TdcToastView>
    with TickerProviderStateMixin {
  late final AnimationController _life =
      AnimationController(vsync: this, duration: widget.duration)
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) _close();
        });
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: TdcMotion.base,
  );
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _enter.forward();
    _life.forward();
  }

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    _life.stop();
    await _enter.animateBack(0);
    widget.onClosed();
  }

  @override
  void dispose() {
    _life.dispose();
    _enter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final t = CurvedAnimation(parent: _enter, curve: TdcMotion.curve);
    return Positioned(
      left: TdcSpacing.md,
      right: TdcSpacing.md,
      bottom: TdcSpacing.lg + MediaQuery.paddingOf(context).bottom,
      child: SafeArea(
        top: false,
        child: Center(
          child: FadeTransition(
            opacity: reduced ? const AlwaysStoppedAnimation(1) : t,
            child: SlideTransition(
              position: reduced
                  ? const AlwaysStoppedAnimation(Offset.zero)
                  : Tween(
                      begin: const Offset(0, 0.3),
                      end: Offset.zero,
                    ).animate(t),
              child: _card(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _card() {
    return Material(
      color: TdcColors.surfaceElevated,
      shape: const RoundedRectangleBorder(
        side: TdcBorder.hover,
        borderRadius: TdcRadius.md,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                TdcSpacing.md,
                TdcSpacing.ms,
                TdcSpacing.sm,
                TdcSpacing.ms,
              ),
              child: Row(
                children: [
                  Icon(
                    widget.icon,
                    size: TdcIconSize.active,
                    color: TdcColors.accent,
                  ),
                  const SizedBox(width: TdcSpacing.ms),
                  Expanded(
                    child: Text(
                      widget.message,
                      style: const TextStyle(
                        color: TdcColors.textPrimary,
                        fontSize: TdcType.sm,
                      ),
                    ),
                  ),
                  if (widget.actionLabel != null)
                    TextButton(
                      onPressed: () {
                        widget.onAction?.call();
                        tdcHaptic();
                        _close();
                      },
                      child: Text(
                        widget.actionLabel!,
                        style: const TextStyle(
                          color: TdcColors.accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    )
                  else
                    IconButton(
                      tooltip: 'Fermer',
                      iconSize: TdcIconSize.badge,
                      color: TdcColors.textMuted,
                      onPressed: _close,
                      icon: const Icon(TdcIcons.close),
                    ),
                ],
              ),
            ),
            AnimatedBuilder(
              animation: _life,
              builder: (_, __) => LinearProgressIndicator(
                value: 1 - _life.value,
                minHeight: 2,
                backgroundColor: Colors.transparent,
                color: TdcColors.accent.withValues(alpha: 0.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
