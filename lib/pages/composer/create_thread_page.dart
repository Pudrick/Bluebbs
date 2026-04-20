import 'package:bluefish/auth/auth_session_manager.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:bluefish/models/composer/composer_attachment.dart';
import 'package:bluefish/models/internal_settings.dart';
import 'package:bluefish/models/composer/reply_draft.dart';
import 'package:bluefish/models/composer/thread_draft.dart';
import 'package:bluefish/network/http_client.dart';
import 'package:bluefish/router/app_routes.dart';
import 'package:bluefish/services/composer/composer_image_upload_service.dart';
import 'package:bluefish/services/composer/thread_video_upload_service.dart';
import 'package:bluefish/services/composer/thread_publish_service.dart';
import 'package:bluefish/services/composer/video_upload_config_service.dart';
import 'package:bluefish/services/vote/vote_create_service.dart';
import 'package:bluefish/utils/floating_snack_bar.dart';
import 'package:bluefish/viewModels/thread_compose_view_model.dart';
import 'package:bluefish/widgets/composer/composer_accessory_panel.dart';
import 'package:bluefish/widgets/composer/composer_image_preview_provider.dart';
import 'package:bluefish/widgets/composer/quill_composer_editor.dart';
import 'package:bluefish/widgets/composer/quill_composer_toolbar.dart';
import 'package:bluefish/widgets/composer/thread_publish_options_dialog.dart';

class CreateThreadPage extends StatelessWidget {
  final ThreadComposeViewModel? viewModel;
  final bool showAppBar;

  const CreateThreadPage({super.key, this.viewModel, this.showAppBar = true});

  @override
  Widget build(BuildContext context) {
    final child = _CreateThreadPageScaffold(showAppBar: showAppBar);
    final currentViewModel = viewModel;

    if (currentViewModel != null) {
      return ChangeNotifierProvider<ThreadComposeViewModel>.value(
        value: currentViewModel,
        child: child,
      );
    }

    return ChangeNotifierProvider<ThreadComposeViewModel>(
      create: (context) => ThreadComposeViewModel(
        publishService: _buildDefaultThreadPublishService(context),
        voteCreateService: _buildDefaultVoteCreateService(context),
        imageUploadService: _buildDefaultComposerImageUploadService(context),
        videoUploadService: _buildDefaultVideoUploadService(context),
      ),
      child: child,
    );
  }
}

ThreadPublishService _buildDefaultThreadPublishService(BuildContext context) {
  try {
    final client = context.read<AppHttpClient>();
    final authSessionManager = context.read<AuthSessionManager>();
    return HupuThreadPublishService(
      client: client,
      authSessionManager: authSessionManager,
    );
  } on ProviderNotFoundException {
    return const _UnavailableThreadPublishService('主贴发送服务未配置。');
  }
}

ComposerImageUploadService _buildDefaultComposerImageUploadService(
  BuildContext context,
) {
  try {
    final authSessionManager = context.read<AuthSessionManager>();
    return HupuComposerImageUploadService(
      authSessionManager: authSessionManager,
      createThreadTopicId: '$mainTopicID',
    );
  } on ProviderNotFoundException {
    return const NoopComposerImageUploadService();
  }
}

ThreadVideoUploadService _buildDefaultVideoUploadService(BuildContext context) {
  try {
    final client = context.read<AppHttpClient>();
    final authSessionManager = context.read<AuthSessionManager>();
    final videoUploadConfigService = context.read<VideoUploadConfigService>();
    return HupuThreadVideoUploadService(
      client: client,
      authSessionManager: authSessionManager,
      videoUploadConfigService: videoUploadConfigService,
    );
  } on ProviderNotFoundException {
    return const StubThreadVideoUploadService();
  }
}

VoteCreateService _buildDefaultVoteCreateService(BuildContext context) {
  try {
    final client = context.read<AppHttpClient>();
    final authSessionManager = context.read<AuthSessionManager>();
    return HupuVoteCreateService(
      client: client,
      imageUploadService: HupuComposerImageUploadService(
        authSessionManager: authSessionManager,
        createThreadTopicId: '$mainTopicID',
      ),
    );
  } on ProviderNotFoundException {
    return const NoopVoteCreateService('投票创建服务未配置。');
  }
}

class _UnavailableThreadPublishService implements ThreadPublishService {
  final String message;

  const _UnavailableThreadPublishService(this.message);

  @override
  Future<ComposerSubmissionReceipt> publishReply(ReplyDraft draft) {
    return Future<ComposerSubmissionReceipt>.error(
      UnsupportedError('Create-thread page does not publish replies.'),
    );
  }

  @override
  Future<ComposerSubmissionReceipt> publishRichTextThread(
    RichTextThreadDraft draft, {
    required ThreadPublishOptions options,
  }) {
    return Future<ComposerSubmissionReceipt>.error(
      ThreadPublishException(message),
    );
  }

  @override
  Future<ComposerSubmissionReceipt> publishVideoThread(
    VideoThreadDraft draft, {
    required ThreadPublishOptions options,
  }) {
    return Future<ComposerSubmissionReceipt>.error(
      ThreadPublishException(message),
    );
  }
}

class _CreateThreadPageScaffold extends StatefulWidget {
  final bool showAppBar;

  const _CreateThreadPageScaffold({required this.showAppBar});

  @override
  State<_CreateThreadPageScaffold> createState() =>
      _CreateThreadPageScaffoldState();
}

class _CreateThreadPageScaffoldState extends State<_CreateThreadPageScaffold> {
  final TextEditingController _titleController = TextEditingController();

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _handlePublishPressed(BuildContext context) async {
    final viewModel = context.read<ThreadComposeViewModel>();
    if (!viewModel.canPublish || viewModel.isSubmitting) {
      return;
    }

    final title = viewModel.currentTitle.trim();
    if (title.runes.length < 4) {
      showFloatingSnackBar(context, '标题不能少于4个字。');
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    final options = await showThreadPublishOptionsDialog(
      context: context,
      initialOptions: viewModel.preferredPublishOptions,
    );

    if (!context.mounted || options == null) {
      return;
    }

    try {
      final receipt = await viewModel.publishCurrentDraft(options: options);
      if (!context.mounted) {
        return;
      }

      showFloatingSnackBar(context, receipt.summary);
      context.popOrGoThreadList();
    } on ThreadPublishException catch (error) {
      if (!context.mounted) {
        return;
      }
      showFloatingSnackBar(context, error.message);
    } catch (_) {
      if (!context.mounted) {
        return;
      }
      showFloatingSnackBar(context, '主贴发送失败，请稍后再试。');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<ThreadComposeViewModel>(
      builder: (context, viewModel, child) {
        if (_titleController.text != viewModel.currentTitle) {
          _titleController.value = TextEditingValue(
            text: viewModel.currentTitle,
            selection: TextSelection.collapsed(
              offset: viewModel.currentTitle.length,
            ),
          );
        }

        final richTextDraft = viewModel.richTextDraft;
        final colorScheme = Theme.of(context).colorScheme;
        final textTheme = Theme.of(context).textTheme;
        final publishIcon = viewModel.isSubmitting
            ? SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: viewModel.canPublish
                      ? colorScheme.onPrimaryContainer
                      : colorScheme.onSurface.withValues(alpha: 0.38),
                ),
              )
            : const Icon(Icons.send_rounded);
        const publishLabel = Text('发布图文主贴');

        return Scaffold(
          appBar: widget.showAppBar
              ? AppBar(
                  automaticallyImplyLeading: false,
                  scrolledUnderElevation: 0,
                  surfaceTintColor: Colors.transparent,
                  leadingWidth: 72,
                  leading: Padding(
                    padding: const EdgeInsetsDirectional.only(start: 12),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton.filledTonal(
                        key: const ValueKey('create_thread_back_button'),
                        tooltip: '返回帖子列表',
                        onPressed: () {
                          context.popOrGoThreadList();
                        },
                        icon: const Icon(Icons.arrow_back_rounded),
                      ),
                    ),
                  ),
                  title: const Text('发送主贴'),
                )
              : null,
          floatingActionButton: FloatingActionButton.extended(
            key: const ValueKey('create_thread_publish_button'),
            onPressed: viewModel.canPublish
                ? () => _handlePublishPressed(context)
                : null,
            icon: publishIcon,
            label: publishLabel,
            elevation: 2,
            extendedPadding: const EdgeInsets.symmetric(horizontal: 18),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
          ),
          floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 124),
              children: [
                TextField(
                  key: const ValueKey('create_thread_title_field'),
                  controller: _titleController,
                  onChanged: viewModel.updateTitle,
                  decoration: InputDecoration(
                    labelText: '主贴标题',
                    hintText: '输入标题',
                    filled: true,
                    fillColor: colorScheme.surfaceContainerLow,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                _RichTextModeSection(
                  key: const ValueKey('rich-text-mode'),
                  draft: richTextDraft,
                ),
                const SizedBox(height: 18),
                const _DualImageVoteComposerCard(),
                const SizedBox(height: 18),
                if (viewModel.statusMessage != null)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(
                      viewModel.statusMessage!,
                      style: textTheme.bodyMedium?.copyWith(height: 1.45),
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

class _RichTextModeSection extends StatelessWidget {
  final RichTextThreadDraft draft;

  const _RichTextModeSection({super.key, required this.draft});

  @override
  Widget build(BuildContext context) {
    final viewModel = context.read<ThreadComposeViewModel>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        QuillComposerToolbar(
          controller: viewModel.richTextController,
          onInsertDivider: viewModel.insertDividerEmbed,
          onInsertDetails: viewModel.insertDetailsEmbed,
          onInsertImagePlaceholder: viewModel.pickAndInsertImage,
          onInsertVideoPlaceholder: viewModel.pickAndInsertVideo,
        ),
        const SizedBox(height: 12),
        QuillComposerEditor(
          controller: viewModel.richTextController,
          placeholder: '开始输入主贴正文',
          onDetailsEmbedChanged: viewModel.updateDetailsEmbed,
          onDetailsEmbedPickBodyImage: viewModel.pickImageForDetailsEmbed,
          onImagePlaceholderChanged: viewModel.updateImagePlaceholderEmbed,
          attachmentById: viewModel.findRichTextAttachmentById,
          onEmbedRemoved: viewModel.removeRichTextEmbed,
        ),
        const SizedBox(height: 12),
        ComposerAccessoryPanel(
          title: '附件与后续扩展',
          description:
              '已选择的图片和视频附件会显示在这里，过大的正文预览会按设置自动缩放，后续接入真实上传时会继续复用这层附件能力。',
          attachments: draft.attachments,
          onRemoveAttachment: viewModel.removeRichTextAttachment,
        ),
      ],
    );
  }
}

class _DualImageVoteComposerCard extends StatefulWidget {
  const _DualImageVoteComposerCard();

  @override
  State<_DualImageVoteComposerCard> createState() =>
      _DualImageVoteComposerCardState();
}

class _DualImageVoteComposerCardState
    extends State<_DualImageVoteComposerCard> {
  final TextEditingController _voteTitleController = TextEditingController();
  final List<TextEditingController> _optionControllers =
      List<TextEditingController>.generate(
        2,
        (_) => TextEditingController(),
        growable: false,
      );

  @override
  void dispose() {
    _voteTitleController.dispose();
    for (final controller in _optionControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<ThreadComposeViewModel>(
      builder: (context, viewModel, child) {
        final voteDraft = viewModel.voteDraft;
        final colorScheme = Theme.of(context).colorScheme;
        final textTheme = Theme.of(context).textTheme;

        if (voteDraft == null) {
          return Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '投票扩展',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '当前已接入双图投票创建流程。开启后需要填写投票标题、两个选项描述，并分别选择一张图片。',
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  key: const ValueKey(
                    'create_thread_enable_dual_image_vote_button',
                  ),
                  onPressed: viewModel.enableDualImageVote,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: const Text('添加双图投票'),
                ),
              ],
            ),
          );
        }

        _syncControllerText(_voteTitleController, voteDraft.title);
        for (var index = 0; index < _optionControllers.length; index += 1) {
          _syncControllerText(
            _optionControllers[index],
            voteDraft.options[index].content,
          );
        }

        return Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(alpha: 0.6),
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
                          '双图投票',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '固定为 2 个选项、单选。可选设置 1 到 7 天的截止日期。',
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (viewModel.createdVoteId != null) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'voteId ${viewModel.createdVoteId}',
                        style: textTheme.labelLarge?.copyWith(
                          color: colorScheme.onSecondaryContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  IconButton(
                    tooltip: '移除投票',
                    onPressed: viewModel.removeVoteDraft,
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('create_thread_vote_title_field'),
                controller: _voteTitleController,
                onChanged: viewModel.updateVoteTitle,
                decoration: InputDecoration(
                  labelText: '投票标题',
                  hintText: '例如：今天谁发挥更好？',
                  filled: true,
                  fillColor: colorScheme.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              _VoteDeadlineSelector(voteDraft: voteDraft),
              const SizedBox(height: 14),
              for (var index = 0; index < voteDraft.options.length; index += 1)
                Padding(
                  padding: EdgeInsets.only(
                    bottom: index == voteDraft.options.length - 1 ? 0 : 14,
                  ),
                  child: _VoteOptionEditor(
                    index: index,
                    controller: _optionControllers[index],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  void _syncControllerText(TextEditingController controller, String value) {
    if (controller.text == value) {
      return;
    }

    controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }
}

class _VoteDeadlineSelector extends StatelessWidget {
  final ThreadVoteDraft voteDraft;

  const _VoteDeadlineSelector({required this.voteDraft});

  @override
  Widget build(BuildContext context) {
    final viewModel = context.read<ThreadComposeViewModel>();
    final colorScheme = Theme.of(context).colorScheme;
    final enabled = voteDraft.deadlineDays != null;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('设置截止日期'),
                const SizedBox(height: 4),
                Text(
                  enabled ? '${voteDraft.deadlineDays} 天后截止' : '不设置则表示无截止日期',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            key: const ValueKey('create_thread_vote_deadline_switch'),
            value: enabled,
            onChanged: viewModel.updateVoteDeadlineEnabled,
          ),
          if (enabled)
            SizedBox(
              width: 104,
              child: DropdownButtonFormField<int>(
                key: const ValueKey('create_thread_vote_deadline_dropdown'),
                initialValue: voteDraft.deadlineDays ?? 1,
                items: List<DropdownMenuItem<int>>.generate(
                  7,
                  (index) => DropdownMenuItem<int>(
                    value: index + 1,
                    child: Text('${index + 1} 天'),
                  ),
                  growable: false,
                ),
                onChanged: (value) {
                  if (value != null) {
                    viewModel.updateVoteDeadlineDays(value);
                  }
                },
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: colorScheme.surfaceContainerHighest,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _VoteOptionEditor extends StatelessWidget {
  final int index;
  final TextEditingController controller;

  const _VoteOptionEditor({required this.index, required this.controller});

  @override
  Widget build(BuildContext context) {
    return Consumer<ThreadComposeViewModel>(
      builder: (context, viewModel, child) {
        final voteDraft = viewModel.voteDraft!;
        final option = voteDraft.options[index];
        final attachment = option.imageAttachment;
        final colorScheme = Theme.of(context).colorScheme;
        final imageSource = attachment?.localPath?.trim().isNotEmpty == true
            ? attachment!.localPath!.trim()
            : attachment?.remoteUrl?.trim();
        final previewProvider = imageSource == null || imageSource.isEmpty
            ? null
            : resolveComposerImageProvider(imageSource);
        final imageStatus = switch (attachment?.uploadState) {
          ComposerUploadState.uploaded => '图片已就绪',
          ComposerUploadState.uploading => '图片上传中',
          ComposerUploadState.failed => attachment?.errorMessage ?? '图片上传失败',
          ComposerUploadState.pending ||
          null => attachment == null ? '尚未选择图片' : '已选择本地图片',
        };

        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '选项 ${index + 1}',
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              TextField(
                key: ValueKey('create_thread_vote_option_${index}_field'),
                controller: controller,
                onChanged: (value) {
                  viewModel.updateVoteOptionText(index, value);
                },
                decoration: InputDecoration(
                  labelText: '选项描述',
                  hintText: '输入第 ${index + 1} 个选项描述',
                  filled: true,
                  fillColor: colorScheme.surfaceContainerLow,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Container(
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.55),
                    ),
                  ),
                  child: previewProvider == null
                      ? Center(
                          child: Text(
                            '请选择图片',
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        )
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(17),
                          child: Image(
                            key: ValueKey(
                              'create_thread_vote_option_${index}_preview',
                            ),
                            image: previewProvider,
                            fit: BoxFit.cover,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                imageStatus,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  OutlinedButton.icon(
                    key: ValueKey(
                      'create_thread_vote_option_${index}_pick_image_button',
                    ),
                    onPressed: () => viewModel.pickVoteOptionImage(index),
                    icon: const Icon(Icons.image_outlined),
                    label: Text(attachment == null ? '选择图片' : '更换图片'),
                  ),
                  const SizedBox(width: 10),
                  if (attachment != null)
                    TextButton.icon(
                      key: ValueKey(
                        'create_thread_vote_option_${index}_remove_image_button',
                      ),
                      onPressed: () => viewModel.removeVoteOptionImage(index),
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: const Text('移除图片'),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
