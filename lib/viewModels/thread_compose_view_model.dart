import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;

import '../models/composer/composer_attachment.dart';
import '../models/composer/quill_embed_models.dart';
import '../models/composer/thread_draft.dart';
import '../models/composer/thread_edit_restore_result.dart';
import '../services/composer/composer_image_picker_service.dart';
import '../services/composer/composer_image_upload_service.dart';
import '../services/composer/html_export_service.dart';
import '../services/composer/pre_send_delta_post_processor.dart';
import '../services/composer/thread_edit_page_service.dart';
import '../services/composer/thread_edit_restore_service.dart';
import '../services/composer/thread_publish_service.dart';
import '../services/composer/thread_video_upload_service.dart';
import '../services/composer/vote_crop_temp_file_service.dart';
import '../services/vote/vote_create_service.dart';
import '../utils/thread_title_mask_rules.dart';
import 'rich_text_composer_controller.dart';

class ThreadComposeViewModel extends ChangeNotifier {
  final ThreadPublishService _publishService;
  final VoteCreateService _voteCreateService;
  final ComposerImagePickerService _imagePickerService;
  final ThreadEditPageService? _threadEditPageService;
  final ThreadEditRestoreService _threadEditRestoreService;
  final String? _initialEditThreadId;

  late final RichTextComposerController _richTextComposer;

  String _title = '';
  bool _isSpoiler = false;
  bool _isSubmitting = false;
  bool _isRestoringInitialDraft = false;
  String? _statusMessage;
  String? _restoreErrorMessage;
  ThreadVoteDraft? _voteDraft;
  int? _createdVoteId;
  String? _editThreadId;
  int? _topicId;
  ThreadPublishOptions _preferredPublishOptions = const ThreadPublishOptions();
  Future<void>? _restoreFuture;

  ThreadComposeViewModel({
    ThreadPublishService? publishService,
    VoteCreateService? voteCreateService,
    ThreadVideoUploadService? videoUploadService,
    ComposerImagePickerService? imagePickerService,
    ComposerImageUploadService? imageUploadService,
    HtmlExportService? htmlExportService,
    PreSendDeltaPostProcessor? preSendDeltaPostProcessor,
    VoteCropTempFileService? voteCropTempFileService,
    ThreadEditPageService? threadEditPageService,
    ThreadEditRestoreService? threadEditRestoreService,
    String? initialEditThreadId,
  }) : _publishService = publishService ?? const StubThreadPublishService(),
       _voteCreateService = voteCreateService ?? const NoopVoteCreateService(),
       _imagePickerService =
           imagePickerService ?? DeviceComposerImagePickerService(),
       _threadEditPageService = threadEditPageService,
       _threadEditRestoreService =
           threadEditRestoreService ?? const ThreadEditRestoreService(),
       _initialEditThreadId = initialEditThreadId?.trim(),
       _richTextComposer = RichTextComposerController(
         videoUploadService:
             videoUploadService ?? const StubThreadVideoUploadService(),
         imagePickerService:
             imagePickerService ?? DeviceComposerImagePickerService(),
         imageUploadService: imageUploadService,
         htmlExportService: htmlExportService,
         preSendDeltaPostProcessor: preSendDeltaPostProcessor,
         voteCropTempFileService: voteCropTempFileService,
       ) {
    _richTextComposer.addListener(_handleRichTextComposerChanged);
    _syncVoteDraftFromEmbed();
  }

  RichTextThreadDraft get richTextDraft =>
      RichTextThreadDraft.fromComposerContent(
        title: submitTitle,
        content: _richTextComposer.content,
        voteDraft: _voteDraft,
        createdVoteId: _createdVoteId,
        editThreadId: _editThreadId,
        topicId: _topicId,
      );
  bool get isSubmitting => _isSubmitting;
  bool get isRestoringInitialDraft => _isRestoringInitialDraft;
  String? get statusMessage =>
      _richTextComposer.statusMessage ?? _statusMessage;
  String? get restoreErrorMessage => _restoreErrorMessage;
  quill.QuillController get richTextController => _richTextComposer.controller;
  ThreadPublishOptions get preferredPublishOptions => _preferredPublishOptions;
  ThreadVoteDraft? get voteDraft => _voteDraft;
  int? get createdVoteId => _createdVoteId;
  bool get hasVoteDraft => _voteDraft != null;
  BluefishVoteEmbedData? get voteEmbedData => _richTextComposer.voteEmbedData;
  bool get hasVoteEmbed => _richTextComposer.hasVoteEmbed;
  bool get isEditMode =>
      (_editThreadId ?? _initialEditThreadId)?.trim().isNotEmpty == true;
  String get pageTitle => isEditMode ? '编辑主贴' : '发送主贴';
  String get publishButtonLabel => isEditMode ? '保存修改' : '发送主贴';
  bool get isSpoiler => _isSpoiler;

  bool get canPublish {
    if (_isSubmitting || _isRestoringInitialDraft) {
      return false;
    }

    if (_title.trim().isEmpty) {
      return false;
    }

    if (!_richTextComposer.hasPublishableContentExcludingVoteEmbeds &&
        !_richTextComposer.hasVoteEmbed) {
      return false;
    }

    final currentVoteDraft = _voteDraft;
    if (currentVoteDraft != null && !currentVoteDraft.isReadyForSubmit) {
      return false;
    }

    return true;
  }

  String get currentTitle => _title;
  String get submitTitle =>
      buildThreadTitleForSubmission(_title, isSpoiler: _isSpoiler);

  String get richTextPreviewHtml => _richTextComposer.previewHtml;

  Future<void> initialize({bool force = false}) {
    if (!isEditMode) {
      return Future<void>.value();
    }
    if (!force && _restoreFuture != null) {
      return _restoreFuture!;
    }

    final future = _restoreInitialDraft();
    _restoreFuture = future.whenComplete(() {
      _restoreFuture = null;
    });
    return _restoreFuture!;
  }

  Future<void> reloadInitialEditDraft() {
    return initialize(force: true);
  }

  void enableDualImageVote() {
    if (_voteDraft?.type == ThreadVoteType.dualImage) {
      return;
    }

    _updateVoteDraft(ThreadVoteDraft.dualImage());
    _setStatusMessage('已启用双图投票。');
  }

  void removeVoteDraft() {
    if (_voteDraft == null && _createdVoteId == null) {
      return;
    }

    _voteDraft = null;
    _createdVoteId = null;
    _setStatusMessage('已移除投票。');
    notifyListeners();
  }

  void updateVoteTitle(String value) {
    final currentVoteDraft = _voteDraft;
    if (currentVoteDraft == null || currentVoteDraft.title == value) {
      return;
    }

    _updateVoteDraft(currentVoteDraft.copyWith(title: value));
  }

  void updateVoteDeadlineEnabled(bool enabled) {
    final currentVoteDraft = _voteDraft;
    if (currentVoteDraft == null) {
      return;
    }

    if (enabled) {
      _updateVoteDraft(
        currentVoteDraft.copyWith(
          deadlineDays: currentVoteDraft.deadlineDays ?? 1,
        ),
      );
      return;
    }

    _updateVoteDraft(currentVoteDraft.copyWith(clearDeadlineDays: true));
  }

  void updateVoteDeadlineDays(int days) {
    final currentVoteDraft = _voteDraft;
    if (currentVoteDraft == null || currentVoteDraft.deadlineDays == days) {
      return;
    }

    _updateVoteDraft(currentVoteDraft.copyWith(deadlineDays: days));
  }

  void updateVoteOptionText(int index, String value) {
    final currentVoteDraft = _voteDraft;
    if (currentVoteDraft == null ||
        index < 0 ||
        index >= currentVoteDraft.options.length ||
        currentVoteDraft.options[index].content == value) {
      return;
    }

    _updateVoteDraft(
      currentVoteDraft.copyOption(
        index,
        currentVoteDraft.options[index].copyWith(content: value),
      ),
    );
  }

  Future<void> pickVoteOptionImage(int index) async {
    final currentVoteDraft = _voteDraft;
    if (currentVoteDraft == null ||
        index < 0 ||
        index >= currentVoteDraft.options.length) {
      return;
    }

    try {
      final pickedImage = await _imagePickerService.pickImage();
      if (pickedImage == null) {
        _setStatusMessage('已取消选择投票图片。');
        return;
      }

      final attachment = ComposerAttachment(
        id: _createVoteImageAttachmentId(index),
        type: ComposerAttachmentType.image,
        uploadState: ComposerUploadState.pending,
        label: pickedImage.name.trim().isEmpty
            ? '投票图片 ${index + 1}'
            : pickedImage.name.trim(),
        localPath: pickedImage.path,
        thumbnailUrl: pickedImage.path,
        bytes: pickedImage.bytes,
      );

      _updateVoteDraft(
        currentVoteDraft.copyOption(
          index,
          currentVoteDraft.options[index].copyWith(imageAttachment: attachment),
        ),
      );
      _setStatusMessage('已选择投票图片 ${index + 1}。');
    } catch (_) {
      _setStatusMessage('选择投票图片失败，请稍后再试。');
    }
  }

  void removeVoteOptionImage(int index) {
    final currentVoteDraft = _voteDraft;
    if (currentVoteDraft == null ||
        index < 0 ||
        index >= currentVoteDraft.options.length ||
        currentVoteDraft.options[index].imageAttachment == null) {
      return;
    }

    _updateVoteDraft(
      currentVoteDraft.copyOption(
        index,
        currentVoteDraft.options[index].copyWith(clearImageAttachment: true),
      ),
    );
    _setStatusMessage('已移除投票图片 ${index + 1}。');
  }

  void updateTitle(String value) {
    if (_title == value) {
      return;
    }

    _title = value;
    notifyListeners();
  }

  void updateSpoiler(bool value) {
    if (_isSpoiler == value) {
      return;
    }

    _isSpoiler = value;
    notifyListeners();
  }

  void insertDetailsEmbed() {
    _richTextComposer.insertDetailsEmbed();
  }

  void insertDiceEmbed() {
    _richTextComposer.insertDiceEmbed();
  }

  void insertDividerEmbed() {
    _richTextComposer.insertDividerEmbed();
  }

  Future<void> pickAndInsertImage() {
    return _richTextComposer.pickAndInsertImage();
  }

  Future<void> pickAndInsertVideo() {
    return _richTextComposer.pickAndInsertVideoEmbed();
  }

  Future<PickedComposerImage?> pickVoteEmbedImage() {
    return _richTextComposer.pickImageForVoteOption();
  }

  void upsertVoteEmbed(BluefishVoteEmbedData data) {
    _richTextComposer.upsertVoteEmbed(data);
  }

  void removeVoteEmbed() {
    _richTextComposer.removeVoteEmbed();
  }

  Future<BluefishImagePlaceholderEmbedData?> pickImageForDetailsEmbed() {
    return _richTextComposer.pickImageForDetailsEmbed();
  }

  void updateDetailsEmbed(int offset, BluefishDetailsEmbedData data) {
    _richTextComposer.updateDetailsEmbed(offset, data);
  }

  void updateDiceEmbed(int offset, BluefishDiceEmbedData data) {
    _richTextComposer.updateDiceEmbed(offset, data);
  }

  void updateCardLinkEmbed(int offset, BluefishCardLinkEmbedData data) {
    _richTextComposer.updateCardLinkEmbed(offset, data);
  }

  void updateImagePlaceholderEmbed(
    int offset,
    BluefishImagePlaceholderEmbedData data,
  ) {
    _richTextComposer.updateImagePlaceholderEmbed(offset, data);
  }

  void removeRichTextEmbed(int offset) {
    _richTextComposer.removeEmbed(offset);
  }

  void removeRichTextAttachment(String attachmentId) {
    _richTextComposer.removeAttachment(attachmentId);
  }

  ComposerAttachment? findRichTextAttachmentById(String attachmentId) {
    return _richTextComposer.findAttachmentById(attachmentId);
  }

  Future<void> cleanupCurrentVoteCropFiles() {
    return _richTextComposer.cleanupCurrentVoteCropFiles();
  }

  Future<ComposerSubmissionReceipt> publishCurrentDraft({
    ThreadPublishOptions? options,
  }) async {
    final publishOptions = options ?? _preferredPublishOptions;
    _preferredPublishOptions = publishOptions;

    if (!canPublish) {
      throw const ThreadPublishException('当前草稿还不满足发布条件。');
    }

    _isSubmitting = true;
    _statusMessage = null;
    _richTextComposer.setStatusMessage(null);
    notifyListeners();

    try {
      var currentVoteDraft = _voteDraft;
      if (currentVoteDraft != null &&
          (_createdVoteId == null || _createdVoteId! <= 0)) {
        _setStatusMessage('正在创建投票并上传配图。');
        final voteResult = await _voteCreateService.createVote(
          currentVoteDraft,
        );
        _voteDraft = voteResult.draft;
        _createdVoteId = voteResult.voteId;
        currentVoteDraft = voteResult.draft;
      }

      _richTextComposer.resetSubmitBuildCache();
      final submitContent = await _richTextComposer
          .buildSubmitExportedContentAsync(voteId: _createdVoteId);
      final draftForPublish = RichTextThreadDraft.fromComposerContent(
        title: submitTitle,
        content: submitContent,
        voteDraft: currentVoteDraft,
        createdVoteId: _createdVoteId,
        editThreadId: _editThreadId,
        topicId: _topicId,
      );

      if (_createdVoteId != null) {
        _setStatusMessage(isEditMode ? '投票已创建，正在保存主贴修改。' : '投票已创建，正在发送主贴。');
      }

      final receipt = await _publishService.publishRichTextThread(
        draftForPublish,
        options: publishOptions,
      );
      _richTextComposer.replaceContent(
        draftForPublish.composerContent,
        reloadDocument: false,
      );
      _statusMessage = null;
      return receipt;
    } on ThreadVideoUploadException catch (error) {
      throw ThreadPublishException(error.message);
    } on ComposerImageUploadException catch (error) {
      throw ThreadPublishException(error.message);
    } on VoteCreateException catch (error) {
      _setStatusMessage(error.message);
      throw ThreadPublishException(error.message);
    } on ThreadPublishException catch (error) {
      if (_createdVoteId != null) {
        _setStatusMessage(
          isEditMode
              ? '投票已创建，可直接重试主贴保存。${error.message}'
              : '投票已创建，可直接重试主贴发送。${error.message}',
        );
      }
      rethrow;
    } catch (_) {
      throw ThreadPublishException(
        isEditMode ? '主贴保存失败，请稍后再试。' : '主贴发布失败，请稍后再试。',
      );
    } finally {
      _isSubmitting = false;
      notifyListeners();
    }
  }

  void _handleRichTextComposerChanged() {
    _syncVoteDraftFromEmbed();
    notifyListeners();
  }

  void _syncVoteDraftFromEmbed() {
    final embedData = _richTextComposer.voteEmbedData;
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

  void _updateVoteDraft(ThreadVoteDraft nextDraft) {
    final shouldClearCreatedVoteId =
        _voteDraft == null ||
        _voteDraft!.configurationSignature != nextDraft.configurationSignature;
    _voteDraft = nextDraft;
    if (shouldClearCreatedVoteId) {
      _createdVoteId = null;
    }
    notifyListeners();
  }

  void _setStatusMessage(String? value) {
    if (_statusMessage == value) {
      return;
    }

    _statusMessage = value;
    notifyListeners();
  }

  Future<void> _restoreInitialDraft() async {
    final normalizedEditThreadId = _initialEditThreadId?.trim();
    if (normalizedEditThreadId == null || normalizedEditThreadId.isEmpty) {
      return;
    }
    final editPageService = _threadEditPageService;
    if (editPageService == null) {
      _restoreErrorMessage = '编辑页服务未配置，暂时无法恢复原帖内容。';
      _statusMessage = _restoreErrorMessage;
      notifyListeners();
      return;
    }

    _isRestoringInitialDraft = true;
    _restoreErrorMessage = null;
    _statusMessage = '正在恢复原帖内容。';
    notifyListeners();

    try {
      final postData = await editPageService.fetchEditPostData(
        normalizedEditThreadId,
      );
      final restored = _threadEditRestoreService.restore(postData);
      _applyRestoreResult(restored);
      _statusMessage = null;
    } on ThreadEditPageException catch (error) {
      _restoreErrorMessage = error.message;
      _statusMessage = error.message;
    } on ThreadEditRestoreException catch (error) {
      _restoreErrorMessage = error.message;
      _statusMessage = error.message;
    } catch (_) {
      _restoreErrorMessage = '原帖恢复失败，请稍后重试。';
      _statusMessage = _restoreErrorMessage;
    } finally {
      _isRestoringInitialDraft = false;
      notifyListeners();
    }
  }

  void _applyRestoreResult(ThreadEditRestoreResult restored) {
    _isSpoiler = hasSpoilerThreadTitlePrefix(restored.title);
    _title = _isSpoiler
        ? removeSpoilerThreadTitlePrefix(restored.title)
        : restored.title;
    _richTextComposer.replaceContent(restored.composerContent);
    _editThreadId = restored.tid;
    _topicId = restored.topicId;
    _preferredPublishOptions = restored.publishOptions;
    _createdVoteId = restored.createdVoteId;
  }

  String _createVoteImageAttachmentId(int index) {
    _voteImageAttachmentCounter += 1;
    return 'vote-image-$index-${DateTime.now().microsecondsSinceEpoch}-$_voteImageAttachmentCounter';
  }

  @override
  void dispose() {
    _richTextComposer
      ..removeListener(_handleRichTextComposerChanged)
      ..dispose();
    super.dispose();
  }
}

int _voteImageAttachmentCounter = 0;
