import 'package:bluefish/auth/auth_session_manager.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:bluefish/models/internal_settings.dart';
import 'package:bluefish/models/composer/reply_draft.dart';
import 'package:bluefish/models/composer/thread_draft.dart';
import 'package:bluefish/network/http_client.dart';
import 'package:bluefish/router/app_routes.dart';
import 'package:bluefish/services/composer/composer_image_upload_service.dart';
import 'package:bluefish/services/composer/thread_edit_page_service.dart';
import 'package:bluefish/services/composer/thread_video_upload_service.dart';
import 'package:bluefish/services/composer/thread_publish_service.dart';
import 'package:bluefish/services/composer/video_upload_config_service.dart';
import 'package:bluefish/services/composer/vote_crop_temp_file_service.dart';
import 'package:bluefish/services/vote/vote_create_service.dart';
import 'package:bluefish/utils/thread_title_mask_rules.dart';
import 'package:bluefish/utils/floating_snack_bar.dart';
import 'package:bluefish/viewModels/thread_compose_view_model.dart';
import 'package:bluefish/widgets/composer/composer_accessory_panel.dart';
import 'package:bluefish/widgets/composer/quill_composer_editor.dart';
import 'package:bluefish/widgets/composer/quill_composer_toolbar.dart';
import 'package:bluefish/widgets/composer/thread_publish_options_dialog.dart';
import 'package:bluefish/widgets/composer/vote_compose_panel.dart';
import 'package:bluefish/widgets/composer/vote_square_crop_page.dart';

class CreateThreadPage extends StatelessWidget {
  final ThreadComposeViewModel? viewModel;
  final bool showAppBar;
  final String? editThreadId;
  final VoteComposeImageCropper? voteImageCropper;
  final VoteCropTempFileService voteCropTempFileService;

  const CreateThreadPage({
    super.key,
    this.viewModel,
    this.showAppBar = true,
    this.editThreadId,
    this.voteImageCropper,
    this.voteCropTempFileService = const VoteCropTempFileService(),
  });

  @override
  Widget build(BuildContext context) {
    final child = _CreateThreadPageScaffold(
      showAppBar: showAppBar,
      voteImageCropper: voteImageCropper,
      voteCropTempFileService: voteCropTempFileService,
    );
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
        voteCropTempFileService: voteCropTempFileService,
        threadEditPageService: _buildDefaultThreadEditPageService(context),
        initialEditThreadId: editThreadId,
      )..initialize(),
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

ThreadEditPageService? _buildDefaultThreadEditPageService(
  BuildContext context,
) {
  try {
    final client = context.read<AppHttpClient>();
    return ThreadEditPageService(client: client);
  } on ProviderNotFoundException {
    return null;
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
  final VoteComposeImageCropper? voteImageCropper;
  final VoteCropTempFileService voteCropTempFileService;

  const _CreateThreadPageScaffold({
    required this.showAppBar,
    required this.voteImageCropper,
    required this.voteCropTempFileService,
  });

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

  Future<void> _openVotePanel() async {
    final viewModel = context.read<ThreadComposeViewModel>();
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await showVoteComposePanelSheet(
      context: context,
      initialValue: viewModel.voteEmbedData,
      onPickImage: viewModel.pickVoteEmbedImage,
      onCropImage:
          widget.voteImageCropper ??
          (context, sourceImage) => showVoteSquareCropPage(
            context: context,
            sourceImage: sourceImage,
            tempFileService: widget.voteCropTempFileService,
          ),
      voteCropTempFileService: widget.voteCropTempFileService,
    );

    if (!mounted || result == null) {
      return;
    }

    if (result.action == VoteComposePanelAction.confirm) {
      viewModel.upsertVoteEmbed(result.data!);
      return;
    }

    viewModel.removeVoteEmbed();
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
      confirmVerb: viewModel.isEditMode ? '保存' : '发送',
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
      await viewModel.cleanupCurrentVoteCropFiles();
      if (!context.mounted) {
        return;
      }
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
      showFloatingSnackBar(
        context,
        viewModel.isEditMode ? '主贴保存失败，请稍后再试。' : '主贴发送失败，请稍后再试。',
      );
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
        final publishLabel = Text(viewModel.publishButtonLabel);
        final bool shouldShowRestoreState =
            viewModel.isEditMode &&
            (viewModel.isRestoringInitialDraft ||
                (viewModel.restoreErrorMessage?.trim().isNotEmpty == true &&
                    !richTextDraft.hasPublishableContent));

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
                  title: Text(viewModel.pageTitle),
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
            child: shouldShowRestoreState
                ? _EditRestoreStatePanel(
                    isLoading: viewModel.isRestoringInitialDraft,
                    errorMessage: viewModel.restoreErrorMessage,
                    onRetry: viewModel.reloadInitialEditDraft,
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 124),
                    children: [
                      CheckboxListTile(
                        key: const ValueKey('create_thread_spoiler_checkbox'),
                        value: viewModel.isSpoiler,
                        onChanged: viewModel.isSubmitting
                            ? null
                            : (value) =>
                                  viewModel.updateSpoiler(value ?? false),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                        ),
                        controlAffinity: ListTileControlAffinity.leading,
                        tileColor: colorScheme.surfaceContainerLow,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        checkboxShape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6),
                        ),
                        title: Text(
                          '标记为剧透',
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('create_thread_title_field'),
                        controller: _titleController,
                        onChanged: viewModel.updateTitle,
                        decoration: InputDecoration(
                          labelText: '主贴标题',
                          hintText: '输入标题',
                          filled: true,
                          fillColor: colorScheme.surfaceContainerLow,
                          prefixIcon: viewModel.isSpoiler
                              ? const _ThreadTitleSpoilerPrefix()
                              : null,
                          prefixIconConstraints: viewModel.isSpoiler
                              ? const BoxConstraints(minWidth: 0, minHeight: 0)
                              : null,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      _RichTextModeSection(
                        key: const ValueKey('rich-text-mode'),
                        draft: richTextDraft,
                        onOpenVotePanel: _openVotePanel,
                      ),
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

class _ThreadTitleSpoilerPrefix extends StatelessWidget {
  const _ThreadTitleSpoilerPrefix();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return IgnorePointer(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 8, 12),
        child: DecoratedBox(
          key: const ValueKey('create_thread_title_spoiler_prefix'),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: colorScheme.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Text(
              kSpoilerThreadTitlePrefix,
              style: textTheme.labelLarge?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EditRestoreStatePanel extends StatelessWidget {
  final bool isLoading;
  final String? errorMessage;
  final Future<void> Function() onRetry;

  const _EditRestoreStatePanel({
    required this.isLoading,
    required this.errorMessage,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    if (isLoading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: colorScheme.primary),
            const SizedBox(height: 16),
            Text(
              '正在恢复原帖内容…',
              style: textTheme.titleMedium?.copyWith(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 40,
              color: colorScheme.error,
            ),
            const SizedBox(height: 12),
            Text(
              errorMessage ?? '原帖恢复失败，请稍后重试。',
              textAlign: TextAlign.center,
              style: textTheme.bodyLarge?.copyWith(
                color: colorScheme.onSurface,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () {
                onRetry();
              },
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('重试恢复'),
            ),
          ],
        ),
      ),
    );
  }
}

class _RichTextModeSection extends StatelessWidget {
  final RichTextThreadDraft draft;
  final VoidCallback onOpenVotePanel;

  const _RichTextModeSection({
    super.key,
    required this.draft,
    required this.onOpenVotePanel,
  });

  @override
  Widget build(BuildContext context) {
    final viewModel = context.read<ThreadComposeViewModel>();
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        QuillComposerEditor(
          controller: viewModel.richTextController,
          placeholder: '开始输入主贴正文',
          keyboardInset: keyboardInset,
          centerCaretOnAndroidKeyboard: true,
          onDetailsEmbedChanged: viewModel.updateDetailsEmbed,
          onDiceEmbedChanged: viewModel.updateDiceEmbed,
          onCardLinkEmbedChanged: viewModel.updateCardLinkEmbed,
          onDetailsEmbedPickBodyImage: viewModel.pickImageForDetailsEmbed,
          onImagePlaceholderChanged: viewModel.updateImagePlaceholderEmbed,
          attachmentById: viewModel.findRichTextAttachmentById,
          onEmbedRemoved: viewModel.removeRichTextEmbed,
        ),
        const SizedBox(height: 12),
        QuillComposerToolbar(
          controller: viewModel.richTextController,
          onInsertDivider: viewModel.insertDividerEmbed,
          onInsertDetails: viewModel.insertDetailsEmbed,
          onInsertDice: viewModel.insertDiceEmbed,
          onInsertImagePlaceholder: viewModel.pickAndInsertImage,
          onInsertVideoPlaceholder: viewModel.pickAndInsertVideo,
          onInsertVote: onOpenVotePanel,
        ),
        const SizedBox(height: 12),
        ComposerAccessoryPanel(
          title: '附件与后续扩展',
          description: '已选择的图片和视频附件会显示在这里，过大的正文预览会按设置自动缩放。',
          attachments: draft.attachments,
          onRemoveAttachment: viewModel.removeRichTextAttachment,
        ),
      ],
    );
  }
}
