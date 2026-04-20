import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;

import '../models/composer/composer_attachment.dart';
import '../models/composer/quill_embed_models.dart';
import '../models/composer/thread_draft.dart';
import '../services/composer/composer_image_picker_service.dart';
import '../services/composer/composer_image_upload_service.dart';
import '../services/composer/html_export_service.dart';
import '../services/composer/pre_send_delta_post_processor.dart';
import '../services/composer/thread_publish_service.dart';
import '../services/composer/thread_video_upload_service.dart';
import '../services/vote/vote_create_service.dart';
import 'rich_text_composer_controller.dart';

class ThreadComposeViewModel extends ChangeNotifier {
  final ThreadPublishService _publishService;
  final VoteCreateService _voteCreateService;
  final ComposerImagePickerService _imagePickerService;

  late final RichTextComposerController _richTextComposer;

  String _title = '';
  bool _isSubmitting = false;
  String? _statusMessage;
  ThreadVoteDraft? _voteDraft;
  int? _createdVoteId;
  ThreadPublishOptions _preferredPublishOptions = const ThreadPublishOptions();

  ThreadComposeViewModel({
    ThreadPublishService? publishService,
    VoteCreateService? voteCreateService,
    ThreadVideoUploadService? videoUploadService,
    ComposerImagePickerService? imagePickerService,
    ComposerImageUploadService? imageUploadService,
    HtmlExportService? htmlExportService,
    PreSendDeltaPostProcessor? preSendDeltaPostProcessor,
  }) : _publishService = publishService ?? const StubThreadPublishService(),
       _voteCreateService = voteCreateService ?? const NoopVoteCreateService(),
       _imagePickerService =
           imagePickerService ?? DeviceComposerImagePickerService(),
       _richTextComposer = RichTextComposerController(
         videoUploadService:
             videoUploadService ?? const StubThreadVideoUploadService(),
         imagePickerService:
             imagePickerService ?? DeviceComposerImagePickerService(),
         imageUploadService: imageUploadService,
         htmlExportService: htmlExportService,
         preSendDeltaPostProcessor: preSendDeltaPostProcessor,
       ) {
    _richTextComposer.addListener(_handleRichTextComposerChanged);
  }

  RichTextThreadDraft get richTextDraft =>
      RichTextThreadDraft.fromComposerContent(
        title: _title,
        content: _richTextComposer.content,
        voteDraft: _voteDraft,
        createdVoteId: _createdVoteId,
      );
  bool get isSubmitting => _isSubmitting;
  String? get statusMessage =>
      _richTextComposer.statusMessage ?? _statusMessage;
  quill.QuillController get richTextController => _richTextComposer.controller;
  ThreadPublishOptions get preferredPublishOptions => _preferredPublishOptions;
  ThreadVoteDraft? get voteDraft => _voteDraft;
  int? get createdVoteId => _createdVoteId;
  bool get hasVoteDraft => _voteDraft != null;

  bool get canPublish {
    if (_isSubmitting) {
      return false;
    }

    if (_title.trim().isEmpty) {
      return false;
    }

    if (!_richTextComposer.hasPublishableContent) {
      return false;
    }

    final currentVoteDraft = _voteDraft;
    if (currentVoteDraft != null && !currentVoteDraft.isReadyForSubmit) {
      return false;
    }

    return true;
  }

  String get currentTitle => _title;

  String get richTextPreviewHtml => _richTextComposer.previewHtml;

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

  void insertDetailsEmbed() {
    _richTextComposer.insertDetailsEmbed();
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

  Future<BluefishImagePlaceholderEmbedData?> pickImageForDetailsEmbed() {
    return _richTextComposer.pickImageForDetailsEmbed();
  }

  void updateDetailsEmbed(int offset, BluefishDetailsEmbedData data) {
    _richTextComposer.updateDetailsEmbed(offset, data);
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
      final submitContent = await _richTextComposer
          .buildSubmitExportedContentAsync();
      var draftForPublish = RichTextThreadDraft.fromComposerContent(
        title: _title,
        content: submitContent,
        voteDraft: _voteDraft,
        createdVoteId: _createdVoteId,
      );
      final currentVoteDraft = draftForPublish.voteDraft;
      if (currentVoteDraft != null &&
          (draftForPublish.createdVoteId == null ||
              draftForPublish.createdVoteId! <= 0)) {
        _setStatusMessage('正在创建投票并上传配图。');
        final voteResult = await _voteCreateService.createVote(
          currentVoteDraft,
        );
        _voteDraft = voteResult.draft;
        _createdVoteId = voteResult.voteId;
        draftForPublish = draftForPublish.copyWith(
          voteDraft: voteResult.draft,
          createdVoteId: voteResult.voteId,
        );
      }

      if (draftForPublish.createdVoteId != null) {
        _setStatusMessage('投票已创建，正在发送主贴。');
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
        _setStatusMessage('投票已创建，可直接重试主贴发送。${error.message}');
      }
      rethrow;
    } catch (_) {
      throw const ThreadPublishException('主贴发布失败，请稍后再试。');
    } finally {
      _isSubmitting = false;
      notifyListeners();
    }
  }

  void _handleRichTextComposerChanged() {
    if (_statusMessage == null) {
      notifyListeners();
      return;
    }

    notifyListeners();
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
