import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/composer/quill_embed_models.dart';

const List<_DiceQuickPreset> _diceQuickPresets = <_DiceQuickPreset>[
  _DiceQuickPreset(label: '1d6', count: 1, faces: 6),
  _DiceQuickPreset(label: '2d6', count: 2, faces: 6),
  _DiceQuickPreset(label: '3d6', count: 3, faces: 6),
  _DiceQuickPreset(label: '1d100', count: 1, faces: 100),
  _DiceQuickPreset(label: '2d100', count: 2, faces: 100),
  _DiceQuickPreset(label: '3d100', count: 3, faces: 100),
];

class DiceEmbedCard extends StatefulWidget {
  final BluefishDiceEmbedData data;
  final bool readOnly;
  final ValueChanged<BluefishDiceEmbedData>? onChanged;
  final VoidCallback? onRemove;

  const DiceEmbedCard({
    super.key,
    required this.data,
    required this.readOnly,
    this.onChanged,
    this.onRemove,
  });

  @override
  State<DiceEmbedCard> createState() => _DiceEmbedCardState();
}

class _DiceEmbedCardState extends State<DiceEmbedCard> {
  late final TextEditingController _countController;
  late final TextEditingController _facesController;
  bool _isExpanded = false;

  @override
  void initState() {
    super.initState();
    _countController = TextEditingController(text: '${widget.data.count}');
    _facesController = TextEditingController(text: '${widget.data.faces}');
  }

  @override
  void didUpdateWidget(covariant DiceEmbedCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncController(_countController, '${widget.data.count}');
    _syncController(_facesController, '${widget.data.faces}');
  }

  @override
  void dispose() {
    _countController.dispose();
    _facesController.dispose();
    super.dispose();
  }

  void _syncController(TextEditingController controller, String value) {
    if (controller.text == value) {
      return;
    }

    controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  void _updateCount(String rawValue) {
    final nextCount = int.tryParse(rawValue);
    if (nextCount == null) {
      return;
    }

    widget.onChanged?.call(
      widget.data.copyWith(count: nextCount, results: null, sum: null),
    );
  }

  void _updateFaces(String rawValue) {
    final nextFaces = int.tryParse(rawValue);
    if (nextFaces == null) {
      return;
    }

    widget.onChanged?.call(
      widget.data.copyWith(faces: nextFaces, results: null, sum: null),
    );
  }

  void _resetFieldsToCurrentValues() {
    _syncController(_countController, '${widget.data.count}');
    _syncController(_facesController, '${widget.data.faces}');
  }

  void _applyPreset(_DiceQuickPreset preset) {
    _syncController(_countController, '${preset.count}');
    _syncController(_facesController, '${preset.faces}');
    widget.onChanged?.call(
      widget.data.copyWith(
        count: preset.count,
        faces: preset.faces,
        results: null,
        sum: null,
      ),
    );
  }

  void _toggleExpanded() {
    if (widget.readOnly) {
      return;
    }

    setState(() {
      _isExpanded = !_isExpanded;
    });
  }

  Widget _buildSettingsPanel(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      key: const ValueKey('composer-dice-settings-panel'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('composer-dice-count-field'),
                controller: _countController,
                keyboardType: TextInputType.number,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                ],
                decoration: const InputDecoration(labelText: '骰子总数'),
                onChanged: _updateCount,
                onTapOutside: (_) => _resetFieldsToCurrentValues(),
                onEditingComplete: _resetFieldsToCurrentValues,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                key: const ValueKey('composer-dice-faces-field'),
                controller: _facesController,
                keyboardType: TextInputType.number,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                ],
                decoration: const InputDecoration(labelText: '单个面数'),
                onChanged: _updateFaces,
                onTapOutside: (_) => _resetFieldsToCurrentValues(),
                onEditingComplete: _resetFieldsToCurrentValues,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          '快捷预设',
          style: textTheme.labelLarge?.copyWith(
            color: colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in _diceQuickPresets)
              OutlinedButton(
                key: ValueKey('composer-dice-preset-${preset.label}'),
                onPressed: () => _applyPreset(preset),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(preset.label),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      key: const ValueKey('composer-dice-embed'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Icon(
                    Icons.casino_outlined,
                    size: 20,
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '骰子',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (!widget.readOnly && widget.onRemove != null)
                IconButton(
                  key: const ValueKey('composer-dice-remove-button'),
                  tooltip: '移除骰子',
                  onPressed: widget.onRemove,
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
            ],
          ),
          const SizedBox(height: 14),
          DecoratedBox(
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: widget.readOnly
                    ? null
                    : const ValueKey('composer-dice-settings-toggle'),
                borderRadius: BorderRadius.circular(16),
                onTap: widget.readOnly ? null : _toggleExpanded,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.auto_awesome_motion_outlined,
                        size: 18,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '预览',
                        style: textTheme.labelLarge?.copyWith(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        widget.data.notation,
                        style: textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (!widget.readOnly) ...[
                        const SizedBox(width: 12),
                        Text(
                          _isExpanded ? '收起设置' : '展开设置',
                          style: textTheme.labelMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 4),
                        AnimatedRotation(
                          turns: _isExpanded ? 0.5 : 0,
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          child: Icon(
                            Icons.keyboard_arrow_down_rounded,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (!widget.readOnly)
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _isExpanded
                  ? Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: _buildSettingsPanel(context),
                    )
                  : const SizedBox.shrink(),
            ),
        ],
      ),
    );
  }
}

class _DiceQuickPreset {
  final String label;
  final int count;
  final int faces;

  const _DiceQuickPreset({
    required this.label,
    required this.count,
    required this.faces,
  });
}
