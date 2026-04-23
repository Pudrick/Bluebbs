import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/composer/quill_embed_models.dart';
import '../../services/composer/composer_image_picker_service.dart';
import '../../services/composer/vote_crop_temp_file_service.dart';
import 'composer_image_preview_provider.dart';

typedef VoteComposeImagePicker = Future<PickedComposerImage?> Function();
typedef VoteComposeImageCropper =
    Future<PickedComposerImage?> Function(
      BuildContext context,
      PickedComposerImage sourceImage,
    );

enum VoteComposePanelAction { confirm, remove }

class VoteComposePanelResult {
  final VoteComposePanelAction action;
  final BluefishVoteEmbedData? data;

  const VoteComposePanelResult._({required this.action, this.data});

  const VoteComposePanelResult.confirm(BluefishVoteEmbedData data)
    : this._(action: VoteComposePanelAction.confirm, data: data);

  const VoteComposePanelResult.remove()
    : this._(action: VoteComposePanelAction.remove);
}

class VoteComposePanel extends StatefulWidget {
  final BluefishVoteEmbedData? initialValue;
  final VoteComposeImagePicker onPickImage;
  final VoteComposeImageCropper onCropImage;
  final VoteCropTempFileService voteCropTempFileService;
  final ValueChanged<BluefishVoteEmbedData> onConfirm;
  final VoidCallback? onRemove;
  final VoidCallback? onClose;

  const VoteComposePanel({
    super.key,
    required this.initialValue,
    required this.onPickImage,
    required this.onCropImage,
    this.voteCropTempFileService = const VoteCropTempFileService(),
    required this.onConfirm,
    this.onRemove,
    this.onClose,
  });

  @override
  State<VoteComposePanel> createState() => _VoteComposePanelState();
}

class _VoteComposePanelState extends State<VoteComposePanel> {
  late BluefishVoteType _activeType;
  late BluefishVoteEmbedData _normalDraft;
  late BluefishVoteEmbedData _imageDraft;
  late final TextEditingController _titleController;
  final List<TextEditingController> _optionControllers =
      <TextEditingController>[];
  late Set<String> _initialManagedCropPaths;
  final Set<String> _sessionManagedCropPaths = <String>{};
  bool _didCompletePanelAction = false;

  BluefishVoteEmbedData get _draft => switch (_activeType) {
    BluefishVoteType.normal => _normalDraft,
    BluefishVoteType.image => _imageDraft,
  };

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController();
    _initializeDrafts(widget.initialValue);
    _syncControllersWithDraft();
  }

  @override
  void didUpdateWidget(covariant VoteComposePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previousExternalSignature =
        oldWidget.initialValue?.toJsonString() ?? '';
    final nextExternalSignature = widget.initialValue?.toJsonString() ?? '';
    if (previousExternalSignature == nextExternalSignature) {
      return;
    }

    final sourceDraft = _normalizeDraft(
      widget.initialValue ?? BluefishVoteEmbedData.normal(),
    );
    final nextNormalDraft = _normalizeDraft(
      sourceDraft.type == BluefishVoteType.normal
          ? sourceDraft
          : _buildCompanionDraft(
              sourceDraft,
              targetType: BluefishVoteType.normal,
            ),
    );
    final nextImageDraft = _normalizeDraft(
      sourceDraft.type == BluefishVoteType.image
          ? sourceDraft
          : _buildCompanionDraft(
              sourceDraft,
              targetType: BluefishVoteType.image,
            ),
    );
    _cleanupAbandonedSessionManagedPaths(
      nextNormalDraft: nextNormalDraft,
      nextImageDraft: nextImageDraft,
    );
    _activeType = sourceDraft.type;
    _normalDraft = nextNormalDraft;
    _imageDraft = nextImageDraft;
    _initialManagedCropPaths = _managedCropPathsFromDraft(widget.initialValue);
    _syncControllersWithDraft();
  }

  @override
  void dispose() {
    if (!_didCompletePanelAction && _sessionManagedCropPaths.isNotEmpty) {
      unawaited(
        widget.voteCropTempFileService.deleteFiles(_sessionManagedCropPaths),
      );
      _sessionManagedCropPaths.clear();
    }
    _titleController.dispose();
    for (final controller in _optionControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  Set<String> _managedCropPathsFromDraft(BluefishVoteEmbedData? draft) {
    if (draft == null) {
      return <String>{};
    }

    final paths = <String>{};
    for (final option in draft.options) {
      final imageUrl = option.imageUrl?.trim();
      if (widget.voteCropTempFileService.isManagedCropPath(imageUrl)) {
        paths.add(imageUrl!);
      }
    }
    return paths;
  }

  void _initializeDrafts(BluefishVoteEmbedData? initialValue) {
    final sourceDraft = _normalizeDraft(
      initialValue ?? BluefishVoteEmbedData.normal(),
    );
    _activeType = sourceDraft.type;
    _normalDraft = _normalizeDraft(
      sourceDraft.type == BluefishVoteType.normal
          ? sourceDraft
          : _buildCompanionDraft(
              sourceDraft,
              targetType: BluefishVoteType.normal,
            ),
    );
    _imageDraft = _normalizeDraft(
      sourceDraft.type == BluefishVoteType.image
          ? sourceDraft
          : _buildCompanionDraft(
              sourceDraft,
              targetType: BluefishVoteType.image,
            ),
    );
    _initialManagedCropPaths = _managedCropPathsFromDraft(initialValue);
  }

  BluefishVoteEmbedData _buildCompanionDraft(
    BluefishVoteEmbedData sourceDraft, {
    required BluefishVoteType targetType,
  }) {
    final baseDraft = switch (targetType) {
      BluefishVoteType.normal => BluefishVoteEmbedData.normal(),
      BluefishVoteType.image => BluefishVoteEmbedData.image(),
    };
    return baseDraft.copyWith(
      title: sourceDraft.title,
      deadlineDays: sourceDraft.deadlineDays,
      options: sourceDraft.options,
    );
  }

  Set<String> _activeSessionManagedPathsForDraft(BluefishVoteEmbedData draft) {
    final paths = <String>{};
    for (final option in draft.options) {
      final imageUrl = option.imageUrl?.trim();
      if (imageUrl != null && _sessionManagedCropPaths.contains(imageUrl)) {
        paths.add(imageUrl);
      }
    }
    return paths;
  }

  void _cleanupAbandonedSessionManagedPaths({
    required BluefishVoteEmbedData nextNormalDraft,
    required BluefishVoteEmbedData nextImageDraft,
  }) {
    if (_sessionManagedCropPaths.isEmpty) {
      return;
    }

    final nextActivePaths = <String>{
      ..._activeSessionManagedPathsForDraft(nextNormalDraft),
      ..._activeSessionManagedPathsForDraft(nextImageDraft),
    };
    final abandonedPaths = _sessionManagedCropPaths
        .where((path) => !nextActivePaths.contains(path))
        .toSet();
    if (abandonedPaths.isEmpty) {
      return;
    }

    _sessionManagedCropPaths.removeAll(abandonedPaths);
    unawaited(widget.voteCropTempFileService.deleteFiles(abandonedPaths));
  }

  Future<void> _handleConfirmPressed() async {
    final confirmedDraft = _draft;
    final retainedPaths = _activeSessionManagedPathsForDraft(confirmedDraft);
    final abandonedPaths = _sessionManagedCropPaths
        .where((path) => !retainedPaths.contains(path))
        .toSet();
    _sessionManagedCropPaths.removeAll(abandonedPaths);
    _didCompletePanelAction = true;
    if (abandonedPaths.isNotEmpty) {
      await widget.voteCropTempFileService.deleteFiles(abandonedPaths);
    }
    widget.onConfirm(confirmedDraft);
  }

  Future<void> _handleRemovePressed() async {
    final abandonedPaths = _sessionManagedCropPaths.toSet();
    _sessionManagedCropPaths.clear();
    _didCompletePanelAction = true;
    if (abandonedPaths.isNotEmpty) {
      await widget.voteCropTempFileService.deleteFiles(abandonedPaths);
    }
    widget.onRemove?.call();
  }

  BluefishVoteEmbedData _normalizeDraft(BluefishVoteEmbedData draft) {
    final normalizedOptions = _normalizeOptionsForType(
      draft.type,
      draft.options,
    );
    return draft.copyWith(
      userOptionLimit: draft.type == BluefishVoteType.image
          ? 1
          : draft.userOptionLimit,
      options: normalizedOptions,
    );
  }

  List<BluefishVoteOptionEmbedData> _normalizeOptionsForType(
    BluefishVoteType type,
    List<BluefishVoteOptionEmbedData> options,
  ) {
    if (type == BluefishVoteType.image) {
      return List<BluefishVoteOptionEmbedData>.unmodifiable(
        List<BluefishVoteOptionEmbedData>.generate(2, (index) {
          if (index >= options.length) {
            return const BluefishVoteOptionEmbedData();
          }
          final option = options[index];
          return option.copyWith();
        }, growable: false),
      );
    }

    final normalizedOptions = options
        .map((option) => option.copyWith(imageUrl: null, imageLabel: null))
        .toList(growable: true);
    while (normalizedOptions.length < 2) {
      normalizedOptions.add(const BluefishVoteOptionEmbedData());
    }
    return List<BluefishVoteOptionEmbedData>.unmodifiable(normalizedOptions);
  }

  void _syncControllersWithDraft() {
    if (_titleController.text != _draft.title) {
      _titleController.value = TextEditingValue(
        text: _draft.title,
        selection: TextSelection.collapsed(offset: _draft.title.length),
      );
    }

    while (_optionControllers.length < _draft.options.length) {
      _optionControllers.add(TextEditingController());
    }
    while (_optionControllers.length > _draft.options.length) {
      _optionControllers.removeLast().dispose();
    }

    for (var index = 0; index < _draft.options.length; index += 1) {
      final controller = _optionControllers[index];
      final value = _draft.options[index].text;
      if (controller.text == value) {
        continue;
      }
      controller.value = TextEditingValue(
        text: value,
        selection: TextSelection.collapsed(offset: value.length),
      );
    }
  }

  void _setDrafts({
    BluefishVoteType? nextActiveType,
    BluefishVoteEmbedData? nextNormalDraft,
    BluefishVoteEmbedData? nextImageDraft,
  }) {
    final normalizedNormalDraft = _normalizeDraft(
      (nextNormalDraft ?? _normalDraft).copyWith(type: BluefishVoteType.normal),
    );
    final normalizedImageDraft = _normalizeDraft(
      (nextImageDraft ?? _imageDraft).copyWith(type: BluefishVoteType.image),
    );
    _cleanupAbandonedSessionManagedPaths(
      nextNormalDraft: normalizedNormalDraft,
      nextImageDraft: normalizedImageDraft,
    );
    setState(() {
      _activeType = nextActiveType ?? _activeType;
      _normalDraft = normalizedNormalDraft;
      _imageDraft = normalizedImageDraft;
      _syncControllersWithDraft();
    });
  }

  void _setCurrentDraft(BluefishVoteEmbedData nextDraft) {
    if (_activeType == BluefishVoteType.image) {
      _setDrafts(nextImageDraft: nextDraft);
      return;
    }
    _setDrafts(nextNormalDraft: nextDraft);
  }

  void _updateVoteType(BluefishVoteType type) {
    if (_activeType == type) {
      return;
    }
    setState(() {
      _activeType = type;
      _syncControllersWithDraft();
    });
  }

  void _updateTitle(String value) {
    if (_normalDraft.title == value && _imageDraft.title == value) {
      return;
    }
    _setDrafts(
      nextNormalDraft: _normalDraft.copyWith(title: value),
      nextImageDraft: _imageDraft.copyWith(title: value),
    );
  }

  void _updateSelectionLimit(int value) {
    if (_draft.userOptionLimit == value) {
      return;
    }
    _setCurrentDraft(_draft.copyWith(userOptionLimit: value));
  }

  void _updateDeadlineEnabled(bool enabled) {
    if (enabled) {
      final deadlineDays = _draft.deadlineDays ?? 1;
      _setDrafts(
        nextNormalDraft: _normalDraft.copyWith(deadlineDays: deadlineDays),
        nextImageDraft: _imageDraft.copyWith(deadlineDays: deadlineDays),
      );
      return;
    }

    _setDrafts(
      nextNormalDraft: _normalDraft.copyWith(clearDeadlineDays: true),
      nextImageDraft: _imageDraft.copyWith(clearDeadlineDays: true),
    );
  }

  void _updateDeadlineDays(int value) {
    if (_draft.deadlineDays == value) {
      return;
    }
    _setDrafts(
      nextNormalDraft: _normalDraft.copyWith(deadlineDays: value),
      nextImageDraft: _imageDraft.copyWith(deadlineDays: value),
    );
  }

  void _updateOptionText(int index, String value) {
    if (index < 0 || index >= _draft.options.length) {
      return;
    }
    _setCurrentDraft(
      _draft.copyOption(index, _draft.options[index].copyWith(text: value)),
    );
  }

  Future<void> _pickOptionImage(int index) async {
    if (index < 0 || index >= _draft.options.length) {
      return;
    }

    final pickedImage = await widget.onPickImage();
    if (!mounted || pickedImage == null) {
      return;
    }

    final croppedImage = await widget.onCropImage(context, pickedImage);
    if (!mounted || croppedImage == null) {
      return;
    }

    final label = croppedImage.name.trim().isEmpty
        ? '投票图片 ${index + 1}'
        : croppedImage.name.trim();
    final nextOption = _draft.options[index].copyWith(
      imageUrl: croppedImage.path,
      imageLabel: label,
    );
    if (widget.voteCropTempFileService.isManagedCropPath(croppedImage.path) &&
        !_initialManagedCropPaths.contains(croppedImage.path)) {
      _sessionManagedCropPaths.add(croppedImage.path);
    }

    _setCurrentDraft(_draft.copyOption(index, nextOption));
  }

  void _removeOptionImage(int index) {
    if (index < 0 || index >= _draft.options.length) {
      return;
    }

    _setCurrentDraft(
      _draft.copyOption(
        index,
        _draft.options[index].copyWith(imageUrl: null, imageLabel: null),
      ),
    );
  }

  void _addOption() {
    if (_draft.options.length >= 6) {
      return;
    }

    _setCurrentDraft(
      _draft.copyWith(
        options: <BluefishVoteOptionEmbedData>[
          ..._draft.options,
          const BluefishVoteOptionEmbedData(),
        ],
      ),
    );
  }

  void _removeOption(int index) {
    final nextDraft = _draft.removeOption(index);
    if (identical(nextDraft, _draft)) {
      return;
    }
    _setCurrentDraft(nextDraft);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final hasDeadline = _draft.deadlineDays != null;
    final selectionLimit = _draft.normalizedUserOptionLimit;
    final hasExistingVote = widget.initialValue != null;
    final isNormalVote = _draft.type == BluefishVoteType.normal;
    final showSelectionLimit = isNormalVote && _draft.options.length > 2;

    return Container(
      key: const ValueKey('vote_compose_panel'),
      width: double.infinity,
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
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '投票设置',
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '确认后会在正文中插入一个投票预览块，发送时会自动创建真实投票。',
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.onClose != null)
                IconButton(
                  key: const ValueKey('vote_panel_close_button'),
                  tooltip: '关闭投票面板',
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close_rounded),
                ),
            ],
          ),
          const SizedBox(height: 14),
          SegmentedButton<BluefishVoteType>(
            key: const ValueKey('vote_panel_type_segmented'),
            showSelectedIcon: false,
            segments: const [
              ButtonSegment<BluefishVoteType>(
                value: BluefishVoteType.normal,
                label: Text('普通投票'),
                icon: Icon(Icons.how_to_vote_outlined),
              ),
              ButtonSegment<BluefishVoteType>(
                value: BluefishVoteType.image,
                label: Text('图片投票'),
                icon: Icon(Icons.add_photo_alternate_outlined),
              ),
            ],
            selected: <BluefishVoteType>{_draft.type},
            onSelectionChanged: (selection) {
              if (selection.isEmpty) {
                return;
              }
              _updateVoteType(selection.first);
            },
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('vote_panel_title_field'),
            controller: _titleController,
            onChanged: _updateTitle,
            decoration: InputDecoration(
              labelText: '投票标题',
              hintText: '例如：今天谁发挥更好？',
              filled: true,
              fillColor: colorScheme.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (showSelectionLimit)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: DropdownButtonFormField<int>(
                    key: ValueKey(
                      'vote_panel_limit_dropdown_${_draft.options.length}_$selectionLimit',
                    ),
                    initialValue: selectionLimit,
                    items: List<DropdownMenuItem<int>>.generate(
                      _draft.maxSelectableOptions,
                      (index) => DropdownMenuItem<int>(
                        value: index + 1,
                        child: Text(index == 0 ? '单选' : '最多 ${index + 1} 项'),
                      ),
                      growable: false,
                    ),
                    decoration: InputDecoration(
                      labelText: '可选数量',
                      filled: true,
                      fillColor: colorScheme.surface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onChanged: (value) {
                      if (value != null) {
                        _updateSelectionLimit(value);
                      }
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _VoteDeadlinePanel(
                    draft: _draft,
                    hasDeadline: hasDeadline,
                    onDeadlineEnabledChanged: _updateDeadlineEnabled,
                    onDeadlineDaysChanged: _updateDeadlineDays,
                  ),
                ),
              ],
            )
          else
            _VoteDeadlinePanel(
              draft: _draft,
              hasDeadline: hasDeadline,
              onDeadlineEnabledChanged: _updateDeadlineEnabled,
              onDeadlineDaysChanged: _updateDeadlineDays,
            ),
          const SizedBox(height: 14),
          _VoteOptionEditorSection(
            draft: _draft,
            controllers: _optionControllers,
            onOptionChanged: _updateOptionText,
            onRemoveOption: _removeOption,
            onPickOptionImage: _pickOptionImage,
            onRemoveOptionImage: _removeOptionImage,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (isNormalVote)
                OutlinedButton.icon(
                  key: const ValueKey('vote_panel_add_option_button'),
                  onPressed: _draft.options.length >= 6 ? null : _addOption,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('添加选项'),
                ),
              const Spacer(),
              if (hasExistingVote && widget.onRemove != null) ...[
                TextButton.icon(
                  key: const ValueKey('vote_panel_remove_vote_button'),
                  onPressed: _handleRemovePressed,
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: const Text('移除投票'),
                ),
                const SizedBox(width: 8),
              ],
              FilledButton.icon(
                key: const ValueKey('vote_panel_confirm_button'),
                onPressed: _draft.isReadyForInsert
                    ? _handleConfirmPressed
                    : null,
                icon: const Icon(Icons.check_rounded),
                label: Text(hasExistingVote ? '更新投票' : '确认添加投票'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _VoteOptionEditorSection extends StatelessWidget {
  final BluefishVoteEmbedData draft;
  final List<TextEditingController> controllers;
  final void Function(int index, String value) onOptionChanged;
  final ValueChanged<int> onRemoveOption;
  final ValueChanged<int> onPickOptionImage;
  final ValueChanged<int> onRemoveOptionImage;

  const _VoteOptionEditorSection({
    required this.draft,
    required this.controllers,
    required this.onOptionChanged,
    required this.onRemoveOption,
    required this.onPickOptionImage,
    required this.onRemoveOptionImage,
  });

  @override
  Widget build(BuildContext context) {
    if (draft.type != BluefishVoteType.image) {
      return Column(
        children: [
          for (var index = 0; index < draft.options.length; index += 1)
            Padding(
              padding: EdgeInsets.only(
                bottom: index == draft.options.length - 1 ? 0 : 12,
              ),
              child: _buildEditor(index),
            ),
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _buildEditor(0)),
        const SizedBox(width: 12),
        Expanded(child: _buildEditor(1)),
      ],
    );
  }

  Widget _buildEditor(int index) {
    return _VoteOptionEditor(
      index: index,
      option: draft.options[index],
      controller: controllers[index],
      showImageFields: draft.type == BluefishVoteType.image,
      canRemove: draft.options.length > 2,
      onChanged: (value) => onOptionChanged(index, value),
      onRemove: () => onRemoveOption(index),
      onPickImage: () => onPickOptionImage(index),
      onRemoveImage: () => onRemoveOptionImage(index),
    );
  }
}

class _VoteDeadlinePanel extends StatelessWidget {
  final BluefishVoteEmbedData draft;
  final bool hasDeadline;
  final ValueChanged<bool> onDeadlineEnabledChanged;
  final ValueChanged<int> onDeadlineDaysChanged;

  const _VoteDeadlinePanel({
    required this.draft,
    required this.hasDeadline,
    required this.onDeadlineEnabledChanged,
    required this.onDeadlineDaysChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '截止时间',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Switch(
                key: const ValueKey('vote_panel_deadline_switch'),
                value: hasDeadline,
                onChanged: onDeadlineEnabledChanged,
              ),
            ],
          ),
          Text(
            hasDeadline ? '${draft.deadlineDays} 天后截止' : '不设置则表示无截止时间',
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          if (hasDeadline) ...[
            const SizedBox(height: 10),
            SliderTheme(
              data: SliderTheme.of(
                context,
              ).copyWith(showValueIndicator: ShowValueIndicator.onDrag),
              child: Slider(
                key: const ValueKey('vote_panel_deadline_slider'),
                min: 1,
                max: 7,
                divisions: 6,
                label: '${draft.deadlineDays ?? 1} 天',
                value: (draft.deadlineDays ?? 1).toDouble(),
                onChanged: (value) => onDeadlineDaysChanged(value.round()),
              ),
            ),
            Row(
              children: [
                Text(
                  '1 天',
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                Text(
                  '7 天',
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _VoteOptionEditor extends StatelessWidget {
  final int index;
  final BluefishVoteOptionEmbedData option;
  final TextEditingController controller;
  final bool showImageFields;
  final bool canRemove;
  final ValueChanged<String> onChanged;
  final VoidCallback onRemove;
  final VoidCallback onPickImage;
  final VoidCallback onRemoveImage;

  const _VoteOptionEditor({
    required this.index,
    required this.option,
    required this.controller,
    required this.showImageFields,
    required this.canRemove,
    required this.onChanged,
    required this.onRemove,
    required this.onPickImage,
    required this.onRemoveImage,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final imageUrl = option.imageUrl?.trim();
    final previewProvider = imageUrl == null || imageUrl.isEmpty
        ? null
        : resolveComposerImageProvider(imageUrl);
    final pickImageTooltip = previewProvider == null ? '选择图片' : '更换图片';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '选项 ${index + 1}',
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              if (canRemove)
                IconButton(
                  key: ValueKey('vote_panel_remove_option_${index}_button'),
                  tooltip: '移除选项',
                  onPressed: onRemove,
                  icon: const Icon(Icons.remove_circle_outline_rounded),
                ),
            ],
          ),
          TextField(
            key: ValueKey('vote_panel_option_${index}_field'),
            controller: controller,
            onChanged: onChanged,
            decoration: InputDecoration(
              labelText: '选项内容',
              hintText: '输入第 ${index + 1} 个选项',
              filled: true,
              fillColor: colorScheme.surfaceContainerLow,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          if (showImageFields) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: AspectRatio(
                aspectRatio: 1,
                child: previewProvider == null
                    ? DecoratedBox(
                        decoration: BoxDecoration(
                          color: colorScheme.surfaceContainerHighest,
                        ),
                        child: Center(
                          child: Text(
                            '请选择图片',
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        ),
                      )
                    : Image(
                        key: ValueKey('vote_panel_option_${index}_preview'),
                        image: previewProvider,
                        fit: BoxFit.cover,
                      ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                IconButton.outlined(
                  key: ValueKey('vote_panel_option_${index}_pick_image_button'),
                  onPressed: onPickImage,
                  tooltip: pickImageTooltip,
                  style: IconButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.all(12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.image_outlined),
                ),
                if (previewProvider != null)
                  TextButton.icon(
                    key: ValueKey(
                      'vote_panel_option_${index}_remove_image_button',
                    ),
                    onPressed: onRemoveImage,
                    icon: const Icon(Icons.delete_outline_rounded),
                    label: const Text(
                      '移除图片',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

Future<VoteComposePanelResult?> showVoteComposePanelSheet({
  required BuildContext context,
  required BluefishVoteEmbedData? initialValue,
  required VoteComposeImagePicker onPickImage,
  required VoteComposeImageCropper onCropImage,
  VoteCropTempFileService voteCropTempFileService =
      const VoteCropTempFileService(),
}) {
  return showModalBottomSheet<VoteComposePanelResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) {
      return AnimatedPadding(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: FractionallySizedBox(
          heightFactor: 0.92,
          child: SingleChildScrollView(
            key: const ValueKey('vote_panel_scrollable'),
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: VoteComposePanel(
              initialValue: initialValue,
              onPickImage: onPickImage,
              onCropImage: onCropImage,
              voteCropTempFileService: voteCropTempFileService,
              onConfirm: (data) {
                Navigator.of(
                  sheetContext,
                ).pop(VoteComposePanelResult.confirm(data));
              },
              onRemove: initialValue == null
                  ? null
                  : () async {
                      Navigator.of(
                        sheetContext,
                      ).pop(const VoteComposePanelResult.remove());
                    },
              onClose: () => Navigator.of(sheetContext).maybePop(),
            ),
          ),
        ),
      );
    },
  );
}
