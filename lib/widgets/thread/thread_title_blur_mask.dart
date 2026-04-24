import 'dart:ui';

import 'package:bluefish/utils/thread_title_mask_rules.dart';
import 'package:flutter/material.dart';

class ThreadTitleBlurMask extends StatefulWidget {
  final String title;
  final Widget child;
  final bool enabled;
  final BorderRadius borderRadius;
  final List<ThreadTitleMaskRule> rules;

  const ThreadTitleBlurMask({
    super.key,
    required this.title,
    required this.child,
    this.enabled = true,
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
    this.rules = kThreadTitleMaskRules,
  });

  @override
  State<ThreadTitleBlurMask> createState() => _ThreadTitleBlurMaskState();
}

class _ThreadTitleBlurMaskState extends State<ThreadTitleBlurMask> {
  bool _isRevealed = false;

  @override
  void didUpdateWidget(covariant ThreadTitleBlurMask oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.title != widget.title ||
        oldWidget.enabled != widget.enabled) {
      _isRevealed = false;
    }
  }

  void _reveal() {
    if (_isRevealed) {
      return;
    }

    setState(() {
      _isRevealed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final matchedRule = widget.enabled && !_isRevealed
        ? matchThreadTitleMaskRule(widget.title, rules: widget.rules)
        : null;
    if (matchedRule == null) {
      return widget.child;
    }

    final colorScheme = Theme.of(context).colorScheme;

    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        Positioned.fill(
          child: Semantics(
            button: true,
            label: '显示${matchedRule.label}内容',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _reveal,
              child: ClipRRect(
                borderRadius: widget.borderRadius,
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHighest.withValues(
                        alpha: 0.9,
                      ),
                      border: Border.all(
                        color: colorScheme.outlineVariant.withValues(
                          alpha: 0.56,
                        ),
                      ),
                      borderRadius: widget.borderRadius,
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: _ThreadTitleMaskLabel(
                            label: matchedRule.label,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ThreadTitleMaskLabel extends StatelessWidget {
  final String label;

  const _ThreadTitleMaskLabel({required this.label});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surface.withValues(alpha: 0.82),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.64),
        ),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.visibility_off_outlined,
              size: 14,
              color: colorScheme.onSurface,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: textTheme.labelMedium?.copyWith(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
