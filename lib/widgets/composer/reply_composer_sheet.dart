import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../auth/auth_session_manager.dart';
import '../../models/composer/quill_embed_models.dart';
import '../../models/composer/reply_draft.dart';
import '../../models/composer/thread_draft.dart';
import '../../network/http_client.dart';
import '../../services/composer/composer_clipboard_image_service.dart';
import '../../services/composer/composer_image_picker_service.dart';
import '../../services/composer/composer_image_upload_service.dart';
import '../../services/composer/thread_publish_service.dart';
import '../../services/composer/video_upload_config_service.dart';
import 'package:bluefish/services/composer/thread_video_upload_service.dart';
import '../../services/composer/vote_crop_temp_file_service.dart';
import '../../services/vote/vote_create_service.dart';
import '../../utils/floating_snack_bar.dart';
import '../../viewModels/rich_text_composer_controller.dart';
import 'composer_accessory_panel.dart';
import 'quill_composer_editor.dart';
import 'quill_composer_toolbar.dart';
import 'vote_compose_panel.dart';
import 'vote_square_crop_page.dart';

const Duration replyComposerSheetTransitionDuration = Duration(
  milliseconds: 220,
);
const Duration replyComposerSheetReverseTransitionDuration = Duration(
  milliseconds: 180,
);

class ReplyComposerSubmitResult {
  final ReplyDraft draft;
  final ComposerSubmissionReceipt? receipt;

  const ReplyComposerSubmitResult({required this.draft, this.receipt});
}

Widget buildReplyComposerSheetTransition({
  required Animation<double> animation,
  required Widget child,
}) {
  final curvedAnimation = CurvedAnimation(
    parent: animation,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  final opacityAnimation = CurvedAnimation(
    parent: animation,
    curve: const Interval(0, 0.7, curve: Curves.easeOut),
    reverseCurve: Curves.easeIn,
  );

  return FadeTransition(
    opacity: opacityAnimation,
    child: SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0, 1),
        end: Offset.zero,
      ).animate(curvedAnimation),
      child: child,
    ),
  );
}

Future<ReplyComposerSubmitResult?> showReplyComposerSheet({
  required BuildContext context,
  String? threadId,
  String? quotePid,
  String title = '发送回复',
  String submitLabel = '发送',
  String placeholder = '写下你的回复',
  String? contextLabel,
  String? contextPreview,
  bool allowVideoAttachments = false,
  bool closeOnSubmit = true,
  ComposerClipboardImageService? clipboardImageService,
  ComposerImagePickerService? imagePickerService,
  ComposerImageUploadService? imageUploadService,
  VoteCreateService? voteCreateService,
  VoteComposeImageCropper? voteImageCropper,
  VoteCropTempFileService voteCropTempFileService =
      const VoteCropTempFileService(),
}) {
  return showGeneralDialog<ReplyComposerSubmitResult>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black54,
    transitionDuration: replyComposerSheetTransitionDuration,
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      return buildReplyComposerSheetTransition(
        animation: animation,
        child: child,
      );
    },
    pageBuilder: (context, animation, secondaryAnimation) {
      return ReplyComposerSheet(
        title: title,
        submitLabel: submitLabel,
        threadId: threadId,
        quotePid: quotePid,
        placeholder: placeholder,
        contextLabel: contextLabel,
        contextPreview: contextPreview,
        allowVideoAttachments: allowVideoAttachments,
        closeOnSubmit: closeOnSubmit,
        clipboardImageService: clipboardImageService,
        imagePickerService: imagePickerService,
        imageUploadService: imageUploadService,
        voteCreateService: voteCreateService,
        voteImageCropper: voteImageCropper,
        voteCropTempFileService: voteCropTempFileService,
      );
    },
  );
}

class ReplyComposerSheet extends StatefulWidget {
  final String title;
  final String submitLabel;
  final String? threadId;
  final String? quotePid;
  final String placeholder;
  final String? contextLabel;
  final String? contextPreview;
  final bool allowVideoAttachments;
  final bool closeOnSubmit;
  final ComposerClipboardImageService? clipboardImageService;
  final ComposerImagePickerService? imagePickerService;
  final ComposerImageUploadService? imageUploadService;
  final VoteCreateService? voteCreateService;
  final VoteComposeImageCropper? voteImageCropper;
  final VoteCropTempFileService voteCropTempFileService;

  const ReplyComposerSheet({
    super.key,
    required this.title,
    required this.submitLabel,
    this.threadId,
    this.quotePid,
    this.placeholder = '写下你的回复',
    this.contextLabel,
    this.contextPreview,
    this.allowVideoAttachments = false,
    this.closeOnSubmit = true,
    this.clipboardImageService,
    this.imagePickerService,
    this.imageUploadService,
    this.voteCreateService,
    this.voteImageCropper,
    this.voteCropTempFileService = const VoteCropTempFileService(),
  });

  @override
  State<ReplyComposerSheet> createState() => _ReplyComposerSheetState();
}

class _ReplyComposerSheetState extends State<ReplyComposerSheet>
    with TickerProviderStateMixin {
  static const double _collapsedHeightFactor = 0.9;
  static const double _collapsedSheetInset = 12;
  static const double _collapsedBorderRadius = 28;
  static const double _dragDistanceToFullscreen = 140;
  static const double _fullscreenSnapThreshold = 0.62;
  static const Duration _sheetSnapDuration = Duration(milliseconds: 260);
  static const double _dismissDragThreshold = 120;
  static const double _dismissDragVelocity = 1100;
  static const double _maxDismissDragOffset = 260;

  late final RichTextComposerController _composer;
  bool _isSubmitting = false;
  late final ThreadPublishService _publishService;
  late final VoteCreateService _voteCreateService;
  late final AnimationController _fullscreenController;
  late final AnimationController _dismissOffsetController;
  final GlobalKey<ScaffoldMessengerState> _localScaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();
  ThreadVoteDraft? _voteDraft;
  int? _createdVoteId;

  ReplyDraft get _draft => ReplyDraft.fromComposerContent(
    _composer.content,
    voteDraft: _voteDraft,
    createdVoteId: _createdVoteId,
  );

  @override
  void initState() {
    super.initState();
    _publishService = _buildDefaultPublishService();
    _voteCreateService =
        widget.voteCreateService ?? _buildDefaultVoteCreateService();
    _composer = RichTextComposerController(
      videoUploadService: _buildDefaultVideoUploadService(),
      clipboardImageService:
          widget.clipboardImageService ??
          (defaultTargetPlatform == TargetPlatform.windows
              ? const PlatformComposerClipboardImageService()
              : null),
      imagePickerService: widget.imagePickerService,
      imageUploadService:
          widget.imageUploadService ?? _buildDefaultImageUploadService(),
      voteCropTempFileService: widget.voteCropTempFileService,
      imageAttachmentLabelPrefix: '回复图片',
      videoAttachmentLabel: '回复视频',
      videoUploadStartedMessage: '正在选择并上传回复视频。',
      videoUploadReadyMessage: '回复视频已上传，可随回复一起发送。',
      videoUploadFailedMessage: '回复视频上传失败。',
    )..addListener(_handleComposerChanged);
    _syncVoteDraftFromEmbed();
    _fullscreenController = AnimationController(
      vsync: this,
      duration: _sheetSnapDuration,
    )..addListener(_handleAnimationProgressChanged);
    _dismissOffsetController = AnimationController.unbounded(
      vsync: this,
      value: 0,
    )..addListener(_handleAnimationProgressChanged);
  }

  void _handleAnimationProgressChanged() {
    if (!mounted) {
      return;
    }
    setState(() {});
  }

  void _handleComposerChanged() {
    if (!mounted) {
      return;
    }
    _syncVoteDraftFromEmbed();
    setState(() {});
  }

  void _insertDetailsEmbed() {
    _composer.insertDetailsEmbed();
  }

  void _insertDiceEmbed() {
    _composer.insertDiceEmbed();
  }

  Future<void> _pickAndInsertImage() {
    return _composer.pickAndInsertImage();
  }

  Future<BluefishImagePlaceholderEmbedData?> _pickImageForDetailsEmbed() {
    return _composer.pickImageForDetailsEmbed();
  }

  Future<void> _addVideoPlaceholder() {
    return _composer.addVideoAttachment();
  }

  void _updateDetailsEmbed(int offset, BluefishDetailsEmbedData data) {
    _composer.updateDetailsEmbed(offset, data);
  }

  void _updateDiceEmbed(int offset, BluefishDiceEmbedData data) {
    _composer.updateDiceEmbed(offset, data);
  }

  void _updateCardLinkEmbed(int offset, BluefishCardLinkEmbedData data) {
    _composer.updateCardLinkEmbed(offset, data);
  }

  void _updateImagePlaceholderEmbed(
    int offset,
    BluefishImagePlaceholderEmbedData data,
  ) {
    _composer.updateImagePlaceholderEmbed(offset, data);
  }

  void _removeEmbed(int offset) {
    _composer.removeEmbed(offset);
  }

  void _removeAttachment(String attachmentId) {
    _composer.removeAttachment(attachmentId);
  }

  void _showComposerSnackBar(String message) {
    final messenger = _localScaffoldMessengerKey.currentState;
    if (messenger == null) {
      showFloatingSnackBar(context, message);
      return;
    }

    showFloatingSnackBarWithMessenger(context, messenger, message);
  }

  void _syncVoteDraftFromEmbed() {
    final embedData = _composer.voteEmbedData;
    final nextDraft = embedData == null
        ? null
        : ThreadVoteDraft.fromEmbedData(embedData);
    final currentSignature = _voteDraft?.configurationSignature;
    final nextSignature = nextDraft?.configurationSignature;
    if (currentSignature == nextSignature) {
      _voteDraft = nextDraft;
      return;
    }

    _voteDraft = nextDraft;
    _createdVoteId = null;
  }

  Future<void> _submit() async {
    if (_isSubmitting || !_composer.hasPublishableContentExcludingVoteEmbeds) {
      _composer.setStatusMessage('回复草稿还没有可发送内容。');
      return;
    }

    setState(() {
      _isSubmitting = true;
    });
    _composer.clearStatusMessage();

    try {
      var currentVoteDraft = _voteDraft;
      if (currentVoteDraft != null &&
          (_createdVoteId == null || _createdVoteId! <= 0)) {
        _composer.setStatusMessage('正在创建投票并上传配图。');
        final voteResult = await _voteCreateService.createVote(
          currentVoteDraft,
        );
        _voteDraft = voteResult.draft;
        _createdVoteId = voteResult.voteId;
        currentVoteDraft = voteResult.draft;
      }

      _composer.resetSubmitBuildCache();
      final submitContent = await _composer.buildSubmitExportedContentAsync(
        voteId: _createdVoteId,
      );
      final draftForSubmit =
          ReplyDraft.fromComposerContent(
            submitContent,
            voteDraft: currentVoteDraft,
            createdVoteId: _createdVoteId,
          ).copyWith(
            content: formatReplySubmitContent(submitContent.bodyHtml ?? ''),
          );
      final submissionReceipt = await _publishService.publishReply(
        draftForSubmit,
      );
      final successMessage = submissionReceipt.summary;

      if (!mounted) {
        return;
      }
      if (widget.closeOnSubmit) {
        await _composer.cleanupCurrentVoteCropFiles();
        if (!mounted) {
          return;
        }
        Navigator.of(context).pop(
          ReplyComposerSubmitResult(
            draft: draftForSubmit,
            receipt: submissionReceipt,
          ),
        );
      } else {
        _composer.replaceContent(
          draftForSubmit.composerContent,
          reloadDocument: false,
        );
        _composer.setStatusMessage(successMessage);
      }
    } on ComposerImageUploadException catch (error) {
      if (!mounted) {
        return;
      }
      _showComposerSnackBar(error.message);
    } on VoteCreateException catch (error) {
      if (!mounted) {
        return;
      }
      _showComposerSnackBar(error.message);
    } on ReplyPublishException catch (error) {
      if (!mounted) {
        return;
      }
      if (_createdVoteId != null) {
        _composer.setStatusMessage('投票已创建，可直接重试回复发送。${error.message}');
      }
      _showComposerSnackBar(error.message);
    } catch (_) {
      if (!mounted) {
        return;
      }
      _showComposerSnackBar('回复草稿发送失败。');
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  void _handleSheetResizeDragStart(DragStartDetails details) {
    _fullscreenController.stop();
    _dismissOffsetController.stop();
  }

  void _handleSheetResizeDragUpdate(DragUpdateDetails details) {
    final delta = details.primaryDelta ?? 0;
    if (delta < 0 && _dismissOffsetController.value > 0) {
      _dismissOffsetController.value = (_dismissOffsetController.value + delta)
          .clamp(0.0, _maxDismissDragOffset);
      return;
    }

    if (delta > 0 && _fullscreenController.value <= 0.0) {
      _dismissOffsetController.value = (_dismissOffsetController.value + delta)
          .clamp(0.0, _maxDismissDragOffset);
      return;
    }

    final nextValue =
        (_fullscreenController.value - (delta / _dragDistanceToFullscreen))
            .clamp(0.0, 1.0);
    if (nextValue == _fullscreenController.value) {
      return;
    }
    _fullscreenController.value = nextValue;
  }

  void _handleSheetResizeDragEnd(DragEndDetails details) {
    final velocity = details.velocity.pixelsPerSecond.dy;
    if (_dismissOffsetController.value >= _dismissDragThreshold ||
        velocity >= _dismissDragVelocity) {
      Navigator.of(context).maybePop();
      return;
    }

    if (_dismissOffsetController.value > 0) {
      _dismissOffsetController.animateTo(
        0,
        duration: _sheetSnapDuration,
        curve: Curves.easeOutCubic,
      );
      return;
    }

    final bool shouldCollapse = velocity > 700;
    final bool shouldExpand =
        !shouldCollapse &&
        (velocity < -700 ||
            _fullscreenController.value >= _fullscreenSnapThreshold);
    final target = shouldExpand ? 1.0 : 0.0;

    _fullscreenController.animateTo(target, curve: Curves.easeOutCubic);
  }

  bool get _isFullscreen => _fullscreenController.value >= 0.98;

  void _toggleFullscreen() {
    final target = _isFullscreen ? 0.0 : 1.0;
    _fullscreenController.animateTo(target, curve: Curves.easeOutCubic);
  }

  Future<void> _openVotePanel() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await showVoteComposePanelSheet(
      context: context,
      initialValue: _composer.voteEmbedData,
      onPickImage: _composer.pickImageForVoteOption,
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
      _composer.upsertVoteEmbed(result.data!);
      return;
    }

    _composer.removeVoteEmbed();
  }

  @override
  void dispose() {
    _fullscreenController
      ..removeListener(_handleAnimationProgressChanged)
      ..dispose();
    _dismissOffsetController
      ..removeListener(_handleAnimationProgressChanged)
      ..dispose();
    _composer
      ..removeListener(_handleComposerChanged)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    final statusMessage = _composer.statusMessage;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final fullscreenProgress = _fullscreenController.value;
    final sheetHeightFactor = ui.lerpDouble(
      _collapsedHeightFactor,
      1,
      fullscreenProgress,
    )!;
    final sheetInset = ui.lerpDouble(
      _collapsedSheetInset,
      0,
      fullscreenProgress,
    )!;
    final sheetRadius = ui.lerpDouble(
      _collapsedBorderRadius,
      0,
      fullscreenProgress,
    )!;
    final handleZoneHeight = ui.lerpDouble(24, 32, fullscreenProgress)!;
    final handleWidth = ui.lerpDouble(42, 58, fullscreenProgress)!;
    final handleOpacity = ui.lerpDouble(0.42, 0.8, fullscreenProgress)!;
    final hasContext =
        (widget.contextLabel?.trim().isNotEmpty ?? false) ||
        (widget.contextPreview?.trim().isNotEmpty ?? false);

    return ScaffoldMessenger(
      key: _localScaffoldMessengerKey,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: false,
        body: AnimatedPadding(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.only(bottom: keyboardInset),
          child: SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: FractionallySizedBox(
                heightFactor: sheetHeightFactor,
                child: Padding(
                  padding: EdgeInsets.all(sheetInset),
                  child: Transform.translate(
                    offset: Offset(0, _dismissOffsetController.value),
                    child: Material(
                      key: const ValueKey('reply-composer-sheet-surface'),
                      color: colorScheme.surface,
                      borderRadius: BorderRadius.circular(sheetRadius),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          MouseRegion(
                            cursor: SystemMouseCursors.resizeUpDown,
                            child: GestureDetector(
                              key: const ValueKey(
                                'reply-composer-drag-handle-zone',
                              ),
                              behavior: HitTestBehavior.opaque,
                              onVerticalDragStart: _handleSheetResizeDragStart,
                              onVerticalDragUpdate:
                                  _handleSheetResizeDragUpdate,
                              onVerticalDragEnd: _handleSheetResizeDragEnd,
                              child: SizedBox(
                                height: handleZoneHeight,
                                child: Center(
                                  child: Container(
                                    width: handleWidth,
                                    height: 5,
                                    decoration: BoxDecoration(
                                      color: colorScheme.onSurfaceVariant
                                          .withValues(alpha: handleOpacity),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 16, 16, 12),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        widget.title,
                                        style: textTheme.titleLarge?.copyWith(
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  key: const ValueKey(
                                    'reply-composer-fullscreen-toggle',
                                  ),
                                  tooltip: _isFullscreen ? '恢复默认大小' : '全屏显示',
                                  onPressed: _toggleFullscreen,
                                  icon: Icon(
                                    _isFullscreen
                                        ? Icons.fullscreen_exit_rounded
                                        : Icons.fullscreen_rounded,
                                  ),
                                ),
                                IconButton(
                                  onPressed: () =>
                                      Navigator.of(context).maybePop(),
                                  icon: const Icon(Icons.close_rounded),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: ListView(
                              key: const ValueKey(
                                'reply-composer-content-scroll',
                              ),
                              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                              children: [
                                if (hasContext)
                                  _ComposerContextPreviewCard(
                                    contextLabel: widget.contextLabel,
                                    contextPreview: widget.contextPreview,
                                  ),
                                if (hasContext) const SizedBox(height: 12),
                                QuillComposerEditor(
                                  controller: _composer.controller,
                                  placeholder: widget.placeholder,
                                  keyboardInset: keyboardInset,
                                  centerCaretOnAndroidKeyboard: true,
                                  onDetailsEmbedChanged: _updateDetailsEmbed,
                                  onDiceEmbedChanged: _updateDiceEmbed,
                                  onCardLinkEmbedChanged: _updateCardLinkEmbed,
                                  onDetailsEmbedPickBodyImage:
                                      _pickImageForDetailsEmbed,
                                  onImagePlaceholderChanged:
                                      _updateImagePlaceholderEmbed,
                                  onEmbedRemoved: _removeEmbed,
                                ),
                                const SizedBox(height: 12),
                                QuillComposerToolbar(
                                  controller: _composer.controller,
                                  onInsertDivider: _composer.insertDividerEmbed,
                                  onInsertDetails: _insertDetailsEmbed,
                                  onInsertDice: _insertDiceEmbed,
                                  onInsertImagePlaceholder: _pickAndInsertImage,
                                  onInsertVote: _openVotePanel,
                                  onInsertVideoPlaceholder:
                                      widget.allowVideoAttachments
                                      ? _addVideoPlaceholder
                                      : null,
                                ),
                                const SizedBox(height: 12),
                                ComposerAccessoryPanel(
                                  title: '附件与状态',
                                  description: widget.allowVideoAttachments
                                      ? '已选择的图片会在发送前自动上传，视频会先上传并把远端地址写入回复。'
                                      : '已选择的图片会在发送前自动上传。',
                                  attachments: draft.attachments,
                                  onRemoveAttachment: _removeAttachment,
                                ),
                                if (statusMessage != null) ...[
                                  const SizedBox(height: 12),
                                  Text(
                                    statusMessage,
                                    style: textTheme.bodyMedium?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _composer
                                            .hasPublishableContentExcludingVoteEmbeds
                                        ? '草稿可发送'
                                        : '请先输入正文、插入折叠说明/图片，或添加视频附件',
                                    style: textTheme.bodySmall?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  onPressed: _isSubmitting
                                      ? null
                                      : () => Navigator.of(context).maybePop(),
                                  child: const Text('取消'),
                                ),
                                const SizedBox(width: 8),
                                FilledButton.icon(
                                  onPressed: _isSubmitting ? null : _submit,
                                  icon: _isSubmitting
                                      ? SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: colorScheme.onPrimary,
                                          ),
                                        )
                                      : const Icon(Icons.send_rounded),
                                  label: Text(widget.submitLabel),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  ComposerImageUploadService _buildDefaultImageUploadService() {
    try {
      return HupuComposerImageUploadService(
        authSessionManager: context.read<AuthSessionManager>(),
        replyThreadId: widget.threadId,
      );
    } catch (_) {
      return const NoopComposerImageUploadService();
    }
  }

  ThreadVideoUploadService _buildDefaultVideoUploadService() {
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

  ThreadPublishService _buildDefaultPublishService() {
    final threadId = widget.threadId?.trim();
    if (threadId == null || threadId.isEmpty) {
      return const _UnavailableReplyPublishService('当前回复缺少 tid，暂时无法发送。');
    }

    try {
      final client = context.read<AppHttpClient>();
      final authSessionManager = context.read<AuthSessionManager>();
      return HupuReplyPublishService(
        client: client,
        authSessionManager: authSessionManager,
        threadId: threadId,
        quotePid: widget.quotePid,
      );
    } on ProviderNotFoundException {
      return const _UnavailableReplyPublishService('回复发送服务未配置。');
    }
  }

  VoteCreateService _buildDefaultVoteCreateService() {
    try {
      final client = context.read<AppHttpClient>();
      final authSessionManager = context.read<AuthSessionManager>();
      return HupuVoteCreateService(
        client: client,
        imageUploadService: HupuComposerImageUploadService(
          authSessionManager: authSessionManager,
          replyThreadId: widget.threadId,
        ),
      );
    } on ProviderNotFoundException {
      return const NoopVoteCreateService('投票创建服务未配置。');
    }
  }
}

class _UnavailableReplyPublishService implements ThreadPublishService {
  final String message;

  const _UnavailableReplyPublishService(this.message);

  @override
  Future<ComposerSubmissionReceipt> publishReply(ReplyDraft draft) {
    return Future<ComposerSubmissionReceipt>.error(
      ReplyPublishException(message),
    );
  }

  @override
  Future<ComposerSubmissionReceipt> publishRichTextThread(
    RichTextThreadDraft draft, {
    required ThreadPublishOptions options,
  }) {
    return Future<ComposerSubmissionReceipt>.error(
      UnsupportedError('Reply composer does not publish thread drafts.'),
    );
  }

  @override
  Future<ComposerSubmissionReceipt> publishVideoThread(
    VideoThreadDraft draft, {
    required ThreadPublishOptions options,
  }) {
    return Future<ComposerSubmissionReceipt>.error(
      UnsupportedError('Reply composer does not publish video threads.'),
    );
  }
}

class _ComposerContextPreviewCard extends StatefulWidget {
  static const double _collapsedPreviewHeight = 132;

  final String? contextLabel;
  final String? contextPreview;

  const _ComposerContextPreviewCard({
    required this.contextLabel,
    required this.contextPreview,
  });

  @override
  State<_ComposerContextPreviewCard> createState() =>
      _ComposerContextPreviewCardState();
}

class _ComposerContextPreviewCardState
    extends State<_ComposerContextPreviewCard> {
  final GlobalKey _measurementKey = GlobalKey();
  bool _needsCollapse = false;
  bool _isExpanded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncCollapsedState());
  }

  @override
  void didUpdateWidget(covariant _ComposerContextPreviewCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.contextLabel != widget.contextLabel ||
        oldWidget.contextPreview != widget.contextPreview) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _syncCollapsedState(),
      );
    }
  }

  void _syncCollapsedState() {
    final renderObject = _measurementKey.currentContext?.findRenderObject();
    if (!mounted || renderObject is! RenderBox) {
      return;
    }

    final shouldCollapse =
        renderObject.size.height >
        _ComposerContextPreviewCard._collapsedPreviewHeight;
    if (shouldCollapse == _needsCollapse) {
      return;
    }

    setState(() {
      _needsCollapse = shouldCollapse;
      if (!shouldCollapse) {
        _isExpanded = false;
      }
    });
  }

  void _toggleExpanded() {
    if (!_needsCollapse) {
      return;
    }

    setState(() {
      _isExpanded = !_isExpanded;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final previewText = widget.contextPreview?.trim();
    final hasPreview = previewText != null && previewText.isNotEmpty;

    return LayoutBuilder(
      builder: (context, constraints) {
        final previewBody = _ComposerContextPreviewBody(
          label: widget.contextLabel,
          preview: previewText,
        );
        final previewContent = _needsCollapse && !_isExpanded
            ? SingleChildScrollView(
                physics: const NeverScrollableScrollPhysics(),
                child: previewBody,
              )
            : previewBody;

        return Stack(
          children: [
            Offstage(
              child: SizedBox(
                width: constraints.maxWidth,
                child: _ComposerContextPreviewBody(
                  key: _measurementKey,
                  label: widget.contextLabel,
                  preview: previewText,
                ),
              ),
            ),
            Container(
              key: const ValueKey('reply-composer-context-card'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedSize(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: ClipRect(
                      child: SizedBox(
                        key: const ValueKey('reply-composer-context-preview'),
                        width: double.infinity,
                        height: _needsCollapse && !_isExpanded
                            ? _ComposerContextPreviewCard
                                  ._collapsedPreviewHeight
                            : null,
                        child: Stack(
                          children: [
                            previewContent,
                            if (_needsCollapse && !_isExpanded && hasPreview)
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 0,
                                child: IgnorePointer(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          colorScheme.surfaceContainerLow
                                              .withValues(alpha: 0),
                                          colorScheme.surfaceContainerLow,
                                        ],
                                      ),
                                    ),
                                    child: const SizedBox(height: 52),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (_needsCollapse) ...[
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        key: const ValueKey('reply-composer-context-toggle'),
                        onPressed: _toggleExpanded,
                        icon: AnimatedRotation(
                          turns: _isExpanded ? 0.5 : 0,
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          child: const Icon(Icons.keyboard_arrow_down_rounded),
                        ),
                        label: Text(_isExpanded ? '收起回复' : '展开回复'),
                        style: TextButton.styleFrom(
                          foregroundColor: colorScheme.primary,
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(0, 0),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          visualDensity: VisualDensity.compact,
                          textStyle: textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ComposerContextPreviewBody extends StatelessWidget {
  final String? label;
  final String? preview;

  const _ComposerContextPreviewBody({super.key, this.label, this.preview});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final trimmedLabel = label?.trim();
    final trimmedPreview = preview?.trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (trimmedLabel != null && trimmedLabel.isNotEmpty)
          Text(
            trimmedLabel,
            style: textTheme.labelLarge?.copyWith(
              color: colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        if (trimmedPreview != null && trimmedPreview.isNotEmpty) ...[
          if (trimmedLabel != null && trimmedLabel.isNotEmpty)
            const SizedBox(height: 8),
          DecoratedBox(
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Text(
                trimmedPreview,
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  height: 1.55,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
