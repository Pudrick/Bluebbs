import 'dart:async';
import 'dart:ui';

import 'package:bluefish/models/composer/thread_draft.dart';
import 'package:bluefish/router/app_link_handler.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

const String _theaterHomepageExplanationUrl =
    'https://bbs.hupu.com/57815677.html';
const String _theaterHomepageExplanationPrefix = '理论上说';
const String _theaterHomepageExplanationSuffix = '不会被推到首页';

Future<ThreadPublishOptions?> showThreadPublishOptionsDialog({
  required BuildContext context,
  ThreadPublishOptions initialOptions = const ThreadPublishOptions(),
  String confirmVerb = '发送',
}) {
  return showGeneralDialog<ThreadPublishOptions>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 220),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curvedAnimation = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );

      return FadeTransition(
        opacity: curvedAnimation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.97, end: 1).animate(curvedAnimation),
          child: child,
        ),
      );
    },
    pageBuilder: (context, animation, secondaryAnimation) {
      return _ThreadPublishOptionsDialog(
        initialOptions: initialOptions,
        confirmVerb: confirmVerb,
      );
    },
  );
}

class _ThreadPublishOptionsDialog extends StatefulWidget {
  final ThreadPublishOptions initialOptions;
  final String confirmVerb;

  const _ThreadPublishOptionsDialog({
    required this.initialOptions,
    required this.confirmVerb,
  });

  @override
  State<_ThreadPublishOptionsDialog> createState() =>
      _ThreadPublishOptionsDialogState();
}

class _ThreadPublishOptionsDialogState
    extends State<_ThreadPublishOptionsDialog> {
  late ThreadPublishOptions _options;

  @override
  void initState() {
    super.initState();
    _options = widget.initialOptions;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        colorScheme.scrim.withValues(alpha: 0.22),
                        colorScheme.scrim.withValues(alpha: 0.3),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 920),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                  child: Column(
                    key: const ValueKey('thread_publish_options_dialog'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '选择发送位置',
                                  style: textTheme.headlineSmall?.copyWith(
                                    color: colorScheme.onSurface,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                // const SizedBox(height: 6),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          IconButton.filledTonal(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.close_rounded),
                            tooltip: '关闭发送选项',
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Expanded(
                        child: _DestinationSelector(
                          selectedDestination: _options.destination,
                          onDestinationSelected: (destination) {
                            setState(() {
                              _options = _options.copyWith(
                                destination: destination,
                              );
                            });
                          },
                        ),
                      ),
                      const SizedBox(height: 18),
                      _VisibilitySelector(
                        visibility: _options.visibility,
                        onVisibilityChanged: (visibility) {
                          setState(() {
                            _options = _options.copyWith(
                              visibility: visibility,
                            );
                          });
                        },
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              key: const ValueKey(
                                'thread_publish_cancel_button',
                              ),
                              onPressed: () => Navigator.of(context).pop(),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(54),
                              ),
                              child: const Text('取消'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton.icon(
                              key: const ValueKey(
                                'thread_publish_confirm_button',
                              ),
                              onPressed: () {
                                Navigator.of(context).pop(_options);
                              },
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(54),
                              ),
                              icon: const Icon(Icons.send_rounded),
                              label: Text(
                                '${widget.confirmVerb}到${_options.destinationLabel}',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DestinationSelector extends StatelessWidget {
  final ThreadPublishDestination selectedDestination;
  final ValueChanged<ThreadPublishDestination> onDestinationSelected;

  const _DestinationSelector({
    required this.selectedDestination,
    required this.onDestinationSelected,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final useHorizontalLayout = constraints.maxWidth >= 720;
        final colorScheme = Theme.of(context).colorScheme;
        final textTheme = Theme.of(context).textTheme;
        final descriptionTextStyle = textTheme.bodyLarge?.copyWith(
          color: colorScheme.onSurfaceVariant,
          height: 1.45,
        );
        final cards = [
          Expanded(
            child: _DestinationOptionCard(
              key: const ValueKey('thread_publish_destination_main'),
              label: '主版',
              description: _DestinationOptionDescription(
                textStyle: descriptionTextStyle,
                primaryText: '发布到主版。',
                reserveTheaterExplanationSpace: true,
              ),
              icon: const Icon(Icons.dashboard_outlined),
              isSelected:
                  selectedDestination == ThreadPublishDestination.mainBoard,
              onTap: () {
                onDestinationSelected(ThreadPublishDestination.mainBoard);
              },
            ),
          ),
          const SizedBox(width: 16, height: 16),
          Expanded(
            child: _DestinationOptionCard(
              key: const ValueKey('thread_publish_destination_theater'),
              label: '剧场',
              description: _DestinationOptionDescription(
                textStyle: descriptionTextStyle,
                primaryText: '发布到剧场，通常是崩崩崩无关内容。',
                showTheaterExplanation: true,
              ),
              icon: const ImageIcon(AssetImage('assets/puppet.png')),
              isSelected:
                  selectedDestination == ThreadPublishDestination.theater,
              onTap: () {
                onDestinationSelected(ThreadPublishDestination.theater);
              },
            ),
          ),
        ];

        return useHorizontalLayout
            ? IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: cards,
                ),
              )
            : Column(
                children: [cards[0], const SizedBox(height: 16), cards[2]],
              );
      },
    );
  }
}

class _DestinationOptionCard extends StatelessWidget {
  final Key? tapTargetKey;
  final String label;
  final Widget description;
  final Widget icon;
  final bool isSelected;
  final VoidCallback onTap;

  const _DestinationOptionCard({
    Key? key,
    required this.label,
    required this.description,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  }) : tapTargetKey = key;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final baseColor = isSelected
        ? colorScheme.primaryContainer.withValues(alpha: 0.92)
        : colorScheme.surfaceContainerHigh.withValues(alpha: 0.84);
    final outlineColor = isSelected
        ? colorScheme.primary.withValues(alpha: 0.82)
        : colorScheme.outlineVariant.withValues(alpha: 0.55);

    return AnimatedScale(
      scale: isSelected ? 1 : 0.985,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: baseColor,
          borderRadius: BorderRadius.circular(32),
          border: Border.all(color: outlineColor, width: isSelected ? 1.6 : 1),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isSelected ? 0.18 : 0.1),
              blurRadius: isSelected ? 32 : 20,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Material(
          key: tapTargetKey,
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(32),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: isSelected
                              ? colorScheme.primary.withValues(alpha: 0.14)
                              : colorScheme.surface.withValues(alpha: 0.86),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: IconTheme(
                          data: IconThemeData(
                            size: 28,
                            color: isSelected
                                ? colorScheme.primary
                                : colorScheme.onSurfaceVariant,
                          ),
                          child: Center(child: icon),
                        ),
                      ),
                      const Spacer(),
                      AnimatedOpacity(
                        duration: const Duration(milliseconds: 160),
                        opacity: isSelected ? 1 : 0,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '已选择',
                            style: textTheme.labelLarge?.copyWith(
                              color: colorScheme.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    label,
                    style: textTheme.displaySmall?.copyWith(
                      color: colorScheme.onSurface,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  description,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DestinationOptionDescription extends StatelessWidget {
  final TextStyle? textStyle;
  final String primaryText;
  final bool showTheaterExplanation;
  final bool reserveTheaterExplanationSpace;

  const _DestinationOptionDescription({
    required this.textStyle,
    required this.primaryText,
    this.showTheaterExplanation = false,
    this.reserveTheaterExplanationSpace = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final effectiveTextStyle =
        textStyle ??
        TextStyle(color: colorScheme.onSurfaceVariant, height: 1.45);

    Widget? secondaryLine;
    if (showTheaterExplanation) {
      secondaryLine = Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          InkWell(
            key: const ValueKey(
              'thread_publish_destination_theater_explanation_link',
            ),
            borderRadius: BorderRadius.circular(6),
            onTap: () {
              unawaited(
                handleSupportedAppLinkTap(
                  context,
                  _theaterHomepageExplanationUrl,
                ),
              );
            },
            child: Text(
              _theaterHomepageExplanationPrefix,
              style: effectiveTextStyle.copyWith(
                color: colorScheme.primary,
                decoration: TextDecoration.underline,
                decorationColor: colorScheme.primary,
              ),
            ),
          ),
          Text(_theaterHomepageExplanationSuffix, style: effectiveTextStyle),
        ],
      );
    } else if (reserveTheaterExplanationSpace) {
      secondaryLine = SizedBox(
        height: _measureSingleLineHeight(context, effectiveTextStyle),
      );
    }

    return DefaultTextStyle(
      style: effectiveTextStyle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(primaryText),
          if (secondaryLine != null) ...[
            const SizedBox(height: 4),
            secondaryLine,
          ],
        ],
      ),
    );
  }

  double _measureSingleLineHeight(BuildContext context, TextStyle style) {
    final textPainter = TextPainter(
      text: TextSpan(text: ' ', style: style),
      textDirection: Directionality.of(context),
      maxLines: 1,
    )..layout();
    return textPainter.height;
  }
}

class _VisibilitySelector extends StatelessWidget {
  final ThreadPublishVisibility visibility;
  final ValueChanged<ThreadPublishVisibility> onVisibilityChanged;

  const _VisibilitySelector({
    required this.visibility,
    required this.onVisibilityChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.52),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '可见性',
              style: textTheme.titleMedium?.copyWith(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '发送后的可见范围。',
              style: textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<ThreadPublishVisibility>(
                groupValue: visibility,
                backgroundColor: colorScheme.surfaceContainerHighest,
                thumbColor: colorScheme.surface,
                padding: const EdgeInsets.all(4),
                children: const {
                  ThreadPublishVisibility.publicVisible: _VisibilityOptionLabel(
                    key: ValueKey('thread_publish_visibility_public'),
                    icon: Icons.public_outlined,
                    label: '公开可见',
                  ),
                  ThreadPublishVisibility.selfOnly: _VisibilityOptionLabel(
                    key: ValueKey('thread_publish_visibility_self_only'),
                    icon: Icons.lock_person_outlined,
                    label: '仅自己可见',
                  ),
                },
                onValueChanged: (nextVisibility) {
                  if (nextVisibility != null) {
                    onVisibilityChanged(nextVisibility);
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VisibilityOptionLabel extends StatelessWidget {
  final IconData icon;
  final String label;

  const _VisibilityOptionLabel({
    super.key,
    required this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
