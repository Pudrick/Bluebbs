import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;

import '../models/composer/composer_attachment.dart';
import '../models/composer/composer_normalized_rich_text_document.dart';
import '../models/composer/quill_embed_models.dart';
import '../models/composer/quill_draft_utils.dart';
import '../models/composer/rich_text_composer_content.dart';
import '../services/composer/content_export_service.dart';
import '../services/composer/composer_image_picker_service.dart';
import '../services/composer/composer_image_upload_service.dart';
import '../services/composer/html_export_service.dart';
import '../services/composer/json_v3_export_service.dart';
import '../services/composer/pre_send_delta_post_processor.dart';
import '../services/composer/thread_video_upload_service.dart';

class RichTextComposerController extends ChangeNotifier {
  final ThreadVideoUploadService _videoUploadService;
  final ComposerImagePickerService _imagePickerService;
  final ComposerImageUploadService _imageUploadService;
  final ContentExportService _contentExportService;
  final HtmlExportService _htmlExportService;
  final JsonV3ExportService _jsonV3ExportService;
  final PreSendDeltaPostProcessor _preSendDeltaPostProcessor;
  final String _imageAttachmentLabelPrefix;
  final String _videoAttachmentLabel;
  final Duration _videoAttachmentDuration;
  final double _videoAttachmentProgress;
  final String _videoUploadStartedMessage;
  final String _videoUploadReadyMessage;
  final String _videoUploadFailedMessage;

  RichTextComposerContent _content;
  String? _statusMessage;
  bool _isApplyingProgrammaticRichTextUpdate = false;
  bool _isNormalizingCollapsedSelection = false;
  bool _isDisposed = false;

  late final quill.QuillController _controller;

  RichTextComposerController({
    RichTextComposerContent? initialContent,
    ThreadVideoUploadService? videoUploadService,
    ComposerImagePickerService? imagePickerService,
    ComposerImageUploadService? imageUploadService,
    ContentExportService? contentExportService,
    HtmlExportService? htmlExportService,
    JsonV3ExportService? jsonV3ExportService,
    PreSendDeltaPostProcessor? preSendDeltaPostProcessor,
    String imageAttachmentLabelPrefix = '图片',
    String videoAttachmentLabel = '视频草稿',
    Duration videoAttachmentDuration = const Duration(seconds: 42),
    double videoAttachmentProgress = 0.18,
    String videoUploadStartedMessage = '正在模拟上传视频附件。',
    String videoUploadReadyMessage = '视频附件草稿已就绪。',
    String videoUploadFailedMessage = '视频附件上传失败。',
  }) : _videoUploadService =
           videoUploadService ?? const StubThreadVideoUploadService(),
       _imagePickerService =
           imagePickerService ?? DeviceComposerImagePickerService(),
       _imageUploadService =
           imageUploadService ?? const NoopComposerImageUploadService(),
       _contentExportService =
           contentExportService ?? const ContentExportService(),
       _htmlExportService = htmlExportService ?? const HtmlExportService(),
       _jsonV3ExportService =
           jsonV3ExportService ?? const JsonV3ExportService(),
       _preSendDeltaPostProcessor =
           preSendDeltaPostProcessor ??
           const PassthroughPreSendDeltaPostProcessor(),
       _imageAttachmentLabelPrefix = imageAttachmentLabelPrefix,
       _videoAttachmentLabel = videoAttachmentLabel,
       _videoAttachmentDuration = videoAttachmentDuration,
       _videoAttachmentProgress = videoAttachmentProgress,
       _videoUploadStartedMessage = videoUploadStartedMessage,
       _videoUploadReadyMessage = videoUploadReadyMessage,
       _videoUploadFailedMessage = videoUploadFailedMessage,
       _content = initialContent ?? RichTextComposerContent.empty() {
    _controller = quill.QuillController(
      document: _documentFromDeltaJson(_content.deltaJson),
      selection: const TextSelection.collapsed(offset: 0),
    )..addListener(_handleRichTextChanged);
  }

  quill.QuillController get controller => _controller;
  RichTextComposerContent get content => _content;
  String? get statusMessage => _statusMessage;
  bool get hasPublishableContent => _content.hasPublishableContent;

  ComposerNormalizedRichTextDocument get previewDocument =>
      _htmlExportService.buildNormalizedRichTextDocument(_content.deltaJson);

  String get previewHtml => previewDocument.toHtml();
  String get previewJsonV3 =>
      _jsonV3ExportService.exportDocumentJson(previewDocument, pretty: true);
  String get previewContent =>
      _contentExportService.exportDocument(previewDocument);

  RichTextComposerContent buildExportedContent() {
    return _content.copyWith(bodyHtml: previewHtml, clearBodyHtml: false);
  }

  ComposerNormalizedRichTextDocument buildSubmitNormalizedDocument() {
    return _buildSubmitNormalizedDocumentForContent(_content);
  }

  Future<ComposerNormalizedRichTextDocument>
  buildSubmitNormalizedDocumentAsync() async {
    prepareVideoAttachmentsForSubmit();
    await prepareImageAttachmentsForSubmit();
    return buildSubmitNormalizedDocument();
  }

  RichTextComposerContent buildSubmitExportedContent() {
    final bodyHtml = buildSubmitNormalizedDocument().toHtml();
    return _content.copyWith(bodyHtml: bodyHtml, clearBodyHtml: false);
  }

  Future<RichTextComposerContent> buildSubmitExportedContentAsync() async {
    prepareVideoAttachmentsForSubmit();
    await prepareImageAttachmentsForSubmit();
    return buildSubmitExportedContent();
  }

  String buildSubmitJsonV3({bool pretty = false}) {
    return _jsonV3ExportService.exportDocumentJson(
      buildSubmitNormalizedDocument(),
      pretty: pretty,
    );
  }

  Future<String> buildSubmitJsonV3Async({bool pretty = false}) async {
    prepareVideoAttachmentsForSubmit();
    await prepareImageAttachmentsForSubmit();
    return buildSubmitJsonV3(pretty: pretty);
  }

  String buildSubmitContent() {
    return _contentExportService.exportDocument(
      buildSubmitNormalizedDocument(),
    );
  }

  Future<String> buildSubmitContentAsync() async {
    prepareVideoAttachmentsForSubmit();
    await prepareImageAttachmentsForSubmit();
    return buildSubmitContent();
  }

  void prepareVideoAttachmentsForSubmit() {
    final referencedEmbeds = _collectReferencedVideoEmbeds(
      _content.deltaJson,
      depth: 0,
    );
    if (referencedEmbeds.isEmpty) {
      return;
    }

    for (final entry in referencedEmbeds.entries) {
      final attachment = _findAttachmentById(entry.key);
      if (attachment == null) {
        throw const ThreadVideoUploadException('当前视频附件已丢失，请重新插入后再试。');
      }
      if (attachment.uploadState == ComposerUploadState.failed) {
        throw ThreadVideoUploadException(
          attachment.errorMessage?.trim().isNotEmpty == true
              ? attachment.errorMessage!.trim()
              : '视频附件上传失败，请移除后重试。',
        );
      }
      if (attachment.uploadState != ComposerUploadState.uploaded) {
        throw const ThreadVideoUploadException('视频附件仍在上传，请稍候再发。');
      }

      final signedRemoteUrl = attachment.signedRemoteUrl?.trim();
      final remoteUrl = attachment.remoteUrl?.trim();
      final effectiveSourceUrl =
          (signedRemoteUrl != null && signedRemoteUrl.isNotEmpty)
          ? signedRemoteUrl
          : remoteUrl;
      if (effectiveSourceUrl == null || effectiveSourceUrl.isEmpty) {
        throw const ThreadVideoUploadException('视频附件还未生成可用地址，请稍候再试。');
      }
    }
  }

  Future<void> prepareImageAttachmentsForSubmit() async {
    final referencedEmbeds = _collectReferencedImageEmbeds(
      _content.deltaJson,
      depth: 0,
    );
    final uploadTargets = _content.attachments
        .where(
          (attachment) =>
              attachment.type == ComposerAttachmentType.image &&
              referencedEmbeds.containsKey(attachment.id) &&
              (attachment.remoteUrl?.trim().isEmpty ?? true),
        )
        .toList(growable: false);
    if (uploadTargets.isEmpty) {
      return;
    }

    for (var index = 0; index < uploadTargets.length; index += 1) {
      final targetId = uploadTargets[index].id;
      final currentAttachment = _findAttachmentById(targetId);
      if (currentAttachment == null) {
        continue;
      }

      final existingRemoteUrl = currentAttachment.remoteUrl?.trim();
      if (existingRemoteUrl != null && existingRemoteUrl.isNotEmpty) {
        _replaceAttachmentForSubmit(
          _rebuildAttachment(
            currentAttachment,
            uploadState: ComposerUploadState.uploaded,
            remoteUrl: existingRemoteUrl,
            progress: 1,
          ),
          notify: false,
        );
        continue;
      }

      _replaceAttachmentForSubmit(
        _rebuildAttachment(
          currentAttachment,
          uploadState: ComposerUploadState.uploading,
          progress: 0.35,
        ),
      );
      setStatusMessage(
        '正在上传图片 ${index + 1}/${uploadTargets.length}：${currentAttachment.label}',
      );

      try {
        final uploadedAttachment = await _imageUploadService.uploadImage(
          _findAttachmentById(targetId) ?? currentAttachment,
        );
        if (_isDisposed) {
          return;
        }

        _replaceAttachmentForSubmit(
          _rebuildAttachment(
            uploadedAttachment,
            uploadState: ComposerUploadState.uploaded,
            remoteUrl: uploadedAttachment.remoteUrl,
            progress: 1,
          ),
        );
      } on ComposerImageUploadException catch (error) {
        if (_isDisposed) {
          rethrow;
        }

        _replaceAttachmentForSubmit(
          _rebuildAttachment(
            currentAttachment,
            uploadState: ComposerUploadState.failed,
            progress: 0,
            errorMessage: error.message,
          ),
        );
        setStatusMessage(error.message);
        rethrow;
      } catch (_) {
        if (_isDisposed) {
          rethrow;
        }

        const message = '图片上传失败，请稍后再试。';
        _replaceAttachmentForSubmit(
          _rebuildAttachment(
            currentAttachment,
            uploadState: ComposerUploadState.failed,
            progress: 0,
            errorMessage: message,
          ),
        );
        setStatusMessage(message);
        throw const ComposerImageUploadException(message);
      }
    }

    setStatusMessage('图片已上传，正在生成发送内容。');
  }

  ComposerNormalizedRichTextDocument _buildSubmitNormalizedDocumentForContent(
    RichTextComposerContent content,
  ) {
    final processedDeltaJson =
        CompositePreSendDeltaPostProcessor(
          processors: <PreSendDeltaPostProcessor>[
            _preSendDeltaPostProcessor,
            const ImageSourceDeltaPostProcessor(),
          ],
        ).process(
          content.deltaJson,
          context: ComposerDeltaPostProcessContext(
            stage: ComposerDeltaPostProcessStage.submit,
            attachments: content.attachments,
          ),
        );
    return _htmlExportService.buildNormalizedRichTextDocument(
      processedDeltaJson,
    );
  }

  void setStatusMessage(String? value) {
    if (_statusMessage == value) {
      return;
    }

    _statusMessage = value;
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  void clearStatusMessage() {
    setStatusMessage(null);
  }

  void replaceContent(
    RichTextComposerContent nextContent, {
    bool reloadDocument = true,
  }) {
    if (_contentSignature(nextContent) == _contentSignature(_content)) {
      return;
    }

    _content = nextContent;
    if (reloadDocument) {
      _reloadController();
    }
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  void insertDetailsEmbed() {
    _insertBlockEmbedWithLineBreaks(
      BluefishDetailsEmbed(BluefishDetailsEmbedData.initial()),
    );
  }

  void insertDividerEmbed() {
    _insertBlockEmbedWithLineBreaks(const BluefishDividerEmbed());
  }

  Future<void> pickAndInsertImage() async {
    final imagePayload = await _pickImageAttachmentPayload();
    if (imagePayload == null) {
      return;
    }

    _insertPickedImage(imagePayload);
  }

  Future<BluefishImagePlaceholderEmbedData?> pickImageForDetailsEmbed() async {
    final imagePayload = await _pickImageAttachmentPayload();
    if (imagePayload == null) {
      return null;
    }

    return imagePayload.embedData;
  }

  Future<void> pickAndInsertVideoEmbed() async {
    final pendingVideo = ComposerAttachment(
      id: _createComposerId('video-attachment'),
      type: ComposerAttachmentType.video,
      uploadState: ComposerUploadState.uploading,
      label: _videoAttachmentLabel,
      duration: _videoAttachmentDuration,
      progress: _videoAttachmentProgress,
    );
    final embedData = BluefishVideoPlaceholderEmbedData(
      attachmentId: pendingVideo.id,
      label: pendingVideo.label,
    );

    _content = _content.copyWith(
      attachments: <ComposerAttachment>[..._content.attachments, pendingVideo],
      clearBodyHtml: true,
    );
    _statusMessage = _videoUploadStartedMessage;
    _insertBlockEmbedWithLineBreaks(BluefishVideoPlaceholderEmbed(embedData));
    if (!_isDisposed) {
      notifyListeners();
    }

    try {
      final uploaded = await _videoUploadService.uploadVideo(pendingVideo);
      if (_isDisposed) {
        return;
      }

      _replaceAttachmentForSubmit(uploaded, notify: false);
      _updateVideoPlaceholderEmbed(
        uploaded.id,
        (current) => current.copyWith(
          label: uploaded.label,
          sourceUrl: _resolveVideoPreviewSourceUrl(uploaded),
          posterUrl: _resolveVideoPreviewPosterUrl(uploaded),
        ),
      );
      _statusMessage = _videoUploadReadyMessage;
    } on ThreadVideoUploadCanceledException catch (error) {
      if (_isDisposed) {
        return;
      }

      removeAttachment(pendingVideo.id);
      _statusMessage = error.message;
    } on ThreadVideoUploadException catch (error) {
      if (_isDisposed) {
        return;
      }

      _replaceAttachmentForSubmit(
        pendingVideo.copyWith(
          uploadState: ComposerUploadState.failed,
          progress: 0,
          errorMessage: error.message,
        ),
        notify: false,
      );
      _statusMessage = error.message;
    } catch (_) {
      if (_isDisposed) {
        return;
      }

      _replaceAttachmentForSubmit(
        pendingVideo.copyWith(
          uploadState: ComposerUploadState.failed,
          progress: 0,
          errorMessage: _videoUploadFailedMessage,
        ),
        notify: false,
      );
      _statusMessage = _videoUploadFailedMessage;
    }

    if (!_isDisposed) {
      notifyListeners();
    }
  }

  Future<
    ({
      ComposerAttachment attachment,
      BluefishImagePlaceholderEmbedData embedData,
    })?
  >
  _pickImageAttachmentPayload() async {
    try {
      final pickedImage = await _imagePickerService.pickImage();
      if (_isDisposed) {
        return null;
      }
      if (pickedImage == null) {
        setStatusMessage('已取消选择图片。');
        return null;
      }

      return _createImageAttachmentPayload(pickedImage);
    } catch (_) {
      if (_isDisposed) {
        return null;
      }
      setStatusMessage('选择图片失败，请稍后再试。');
      return null;
    }
  }

  Future<void> addVideoAttachment() async {
    final pendingVideo = ComposerAttachment(
      id: _createComposerId('video-attachment'),
      type: ComposerAttachmentType.video,
      uploadState: ComposerUploadState.uploading,
      label: _videoAttachmentLabel,
      duration: _videoAttachmentDuration,
      progress: _videoAttachmentProgress,
    );

    _content = _content.copyWith(
      attachments: <ComposerAttachment>[..._content.attachments, pendingVideo],
      clearBodyHtml: true,
    );
    _statusMessage = _videoUploadStartedMessage;
    if (!_isDisposed) {
      notifyListeners();
    }

    try {
      final uploaded = await _videoUploadService.uploadVideo(pendingVideo);
      if (_isDisposed) {
        return;
      }

      _content = _content.copyWith(
        attachments: _content.attachments
            .map(
              (attachment) =>
                  attachment.id == pendingVideo.id ? uploaded : attachment,
            )
            .toList(growable: false),
        clearBodyHtml: true,
      );
      _statusMessage = _videoUploadReadyMessage;
    } on ThreadVideoUploadCanceledException catch (error) {
      if (_isDisposed) {
        return;
      }

      _content = _content.copyWith(
        attachments: _content.attachments
            .where((attachment) => attachment.id != pendingVideo.id)
            .toList(growable: false),
        clearBodyHtml: true,
      );
      _statusMessage = error.message;
    } on ThreadVideoUploadException catch (error) {
      if (_isDisposed) {
        return;
      }

      _content = _content.copyWith(
        attachments: _content.attachments
            .map((attachment) {
              if (attachment.id != pendingVideo.id) {
                return attachment;
              }
              return attachment.copyWith(
                uploadState: ComposerUploadState.failed,
                progress: 0,
                errorMessage: error.message,
              );
            })
            .toList(growable: false),
        clearBodyHtml: true,
      );
      _statusMessage = error.message;
    } catch (_) {
      if (_isDisposed) {
        return;
      }

      _content = _content.copyWith(
        attachments: _content.attachments
            .map((attachment) {
              if (attachment.id != pendingVideo.id) {
                return attachment;
              }
              return attachment.copyWith(
                uploadState: ComposerUploadState.failed,
                progress: 0,
                errorMessage: _videoUploadFailedMessage,
              );
            })
            .toList(growable: false),
        clearBodyHtml: true,
      );
      _statusMessage = _videoUploadFailedMessage;
    }

    if (!_isDisposed) {
      notifyListeners();
    }
  }

  void updateDetailsEmbed(int offset, BluefishDetailsEmbedData data) {
    _replaceEmbed(offset, BluefishDetailsEmbed(data));
  }

  void updateImagePlaceholderEmbed(
    int offset,
    BluefishImagePlaceholderEmbedData data,
  ) {
    _replaceEmbed(offset, BluefishImagePlaceholderEmbed(data));
  }

  void removeEmbed(int offset) {
    _controller.replaceText(
      offset,
      1,
      '',
      TextSelection.collapsed(offset: offset),
    );
  }

  void removeAttachment(String attachmentId) {
    final nextAttachments = _content.attachments
        .where((attachment) => attachment.id != attachmentId)
        .toList(growable: false);

    if (nextAttachments.length == _content.attachments.length) {
      return;
    }

    _content = _content.copyWith(
      attachments: nextAttachments,
      clearBodyHtml: true,
    );

    final offset = _findImagePlaceholderOffsetByAttachmentId(
      _serializeControllerDelta(),
      attachmentId,
    );
    if (offset != null) {
      _controller.replaceText(
        offset,
        1,
        '',
        TextSelection.collapsed(offset: offset),
      );
      return;
    }

    final videoOffset = _findVideoPlaceholderOffsetByAttachmentId(
      _serializeControllerDelta(),
      attachmentId,
    );
    if (videoOffset != null) {
      _controller.replaceText(
        videoOffset,
        1,
        '',
        TextSelection.collapsed(offset: videoOffset),
      );
      return;
    }

    if (_removeImagePlaceholderFromDetailsEmbeds(attachmentId)) {
      return;
    }

    if (!_isDisposed) {
      notifyListeners();
    }
  }

  void _insertPickedImage(
    ({
      ComposerAttachment attachment,
      BluefishImagePlaceholderEmbedData embedData,
    })
    imagePayload,
  ) {
    _content = _content.copyWith(
      attachments: <ComposerAttachment>[
        ..._content.attachments,
        imagePayload.attachment,
      ],
      clearBodyHtml: true,
    );
    _statusMessage = '已添加图片：${imagePayload.embedData.label}';

    _insertBlockEmbedWithLineBreaks(
      BluefishImagePlaceholderEmbed(imagePayload.embedData),
    );
  }

  ({ComposerAttachment attachment, BluefishImagePlaceholderEmbedData embedData})
  _createImageAttachmentPayload(PickedComposerImage pickedImage) {
    final attachmentId = _createComposerId('image-attachment');
    final label = pickedImage.name.trim().isEmpty
        ? '$_imageAttachmentLabelPrefix ${_content.attachments.length + 1}'
        : pickedImage.name.trim();
    final attachment = ComposerAttachment(
      id: attachmentId,
      type: ComposerAttachmentType.image,
      uploadState: ComposerUploadState.pending,
      label: label,
      localPath: pickedImage.path,
      thumbnailUrl: pickedImage.path,
      bytes: pickedImage.bytes,
    );
    final embedData = BluefishImagePlaceholderEmbedData(
      attachmentId: attachmentId,
      label: label,
      sourceUrl: pickedImage.path,
    );

    return (attachment: attachment, embedData: embedData);
  }

  ComposerAttachment? findAttachmentById(String attachmentId) {
    return _findAttachmentById(attachmentId);
  }

  void _insertBlockEmbedWithLineBreaks(quill.Embeddable embed) {
    final selection = _normalizedSelection();
    final plainText = _controller.document.toPlainText();
    final replaceLength = selection.end - selection.start;
    final hasLeadingNewline =
        selection.start == 0 || plainText[selection.start - 1] == '\n';
    final hasTrailingNewline =
        selection.end >= plainText.length || plainText[selection.end] == '\n';
    _isApplyingProgrammaticRichTextUpdate = true;
    try {
      _controller.replaceText(
        selection.start,
        replaceLength,
        '',
        TextSelection.collapsed(offset: selection.start),
      );

      var insertOffset = selection.start;
      if (!hasLeadingNewline) {
        _controller.replaceText(
          insertOffset,
          0,
          '\n',
          TextSelection.collapsed(offset: insertOffset + 1),
        );
        insertOffset += 1;
      }

      _controller.replaceText(
        insertOffset,
        0,
        embed,
        TextSelection.collapsed(offset: insertOffset + 1),
      );
      insertOffset += 1;

      if (!hasTrailingNewline) {
        _controller.replaceText(
          insertOffset,
          0,
          '\n',
          TextSelection.collapsed(offset: insertOffset + 1),
        );
        insertOffset += 1;
      }

      _controller.updateSelection(
        TextSelection.collapsed(offset: insertOffset),
        quill.ChangeSource.local,
      );
    } finally {
      _isApplyingProgrammaticRichTextUpdate = false;
    }

    _handleRichTextChanged();
  }

  void _replaceEmbed(int offset, quill.Embeddable embed) {
    _isApplyingProgrammaticRichTextUpdate = true;
    try {
      _controller.replaceText(
        offset,
        1,
        embed,
        TextSelection.collapsed(offset: offset + 1),
      );
    } finally {
      _isApplyingProgrammaticRichTextUpdate = false;
    }

    _handleRichTextChanged();
  }

  TextSelection _normalizedSelection() {
    final selection = _controller.selection;
    if (selection.isValid) {
      return selection;
    }

    final fallbackOffset = (_controller.document.length - 1).clamp(
      0,
      _controller.document.length,
    );
    return TextSelection.collapsed(offset: fallbackOffset);
  }

  void _handleRichTextChanged() {
    if (_isApplyingProgrammaticRichTextUpdate) {
      return;
    }

    if (_normalizeCollapsedSelectionAroundBlockEmbeds()) {
      return;
    }

    final nextDeltaJson = _serializeControllerDelta();
    final nextAttachments = _synchronizeAttachments(nextDeltaJson);

    final deltaChanged =
        _deltaSignature(nextDeltaJson) != _deltaSignature(_content.deltaJson);
    final attachmentsChanged =
        _attachmentSignature(nextAttachments) !=
        _attachmentSignature(_content.attachments);

    if (!deltaChanged && !attachmentsChanged) {
      return;
    }

    _content = _content.copyWith(
      deltaJson: nextDeltaJson,
      attachments: nextAttachments,
      clearBodyHtml: true,
    );
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  bool _normalizeCollapsedSelectionAroundBlockEmbeds() {
    if (_isNormalizingCollapsedSelection) {
      return false;
    }

    final selection = _controller.selection;
    if (!selection.isValid || !selection.isCollapsed) {
      return false;
    }

    final deltaJson = _serializeControllerDelta();
    final normalizedSelection = normalizedCollapsedSelectionForBlockEmbeds(
      deltaJson: deltaJson,
      plainText: _controller.document.toPlainText(),
      selection: selection,
    );
    if (normalizedSelection == null || normalizedSelection == selection) {
      return false;
    }

    _isNormalizingCollapsedSelection = true;
    try {
      _controller.updateSelection(
        normalizedSelection,
        quill.ChangeSource.local,
      );
    } finally {
      _isNormalizingCollapsedSelection = false;
    }
    return true;
  }

  List<ComposerAttachment> _synchronizeAttachments(
    List<Map<String, dynamic>> deltaJson,
  ) {
    final referencedEmbeds = _collectReferencedImageEmbeds(deltaJson, depth: 0);
    final referencedVideoEmbeds = _collectReferencedVideoEmbeds(
      deltaJson,
      depth: 0,
    );
    final existingImageAttachmentIds = _content.attachments
        .where((attachment) => attachment.type == ComposerAttachmentType.image)
        .map((attachment) => attachment.id)
        .toSet();
    final existingVideoAttachmentIds = _content.attachments
        .where((attachment) => attachment.type == ComposerAttachmentType.video)
        .map((attachment) => attachment.id)
        .toSet();

    final synchronizedAttachments = _content.attachments
        .where(
          (attachment) =>
              (attachment.type != ComposerAttachmentType.image ||
                  referencedEmbeds.containsKey(attachment.id)) &&
              (attachment.type != ComposerAttachmentType.video ||
                  referencedVideoEmbeds.containsKey(attachment.id)),
        )
        .map((attachment) {
          if (attachment.type == ComposerAttachmentType.image) {
            final embed = referencedEmbeds[attachment.id];
            if (embed == null) {
              return attachment;
            }
            return attachment.copyWith(label: embed.label);
          }

          if (attachment.type == ComposerAttachmentType.video) {
            final embed = referencedVideoEmbeds[attachment.id];
            if (embed == null) {
              return attachment;
            }
            return attachment.copyWith(
              label: embed.label,
              localPath:
                  attachment.localPath ??
                  _resolveLocalMediaPath(embed.sourceUrl),
              thumbnailUrl: attachment.thumbnailUrl ?? embed.posterUrl,
            );
          }

          return attachment;
        })
        .toList(growable: false);

    final addedImageAttachments = referencedEmbeds.entries
        .where((entry) => !existingImageAttachmentIds.contains(entry.key))
        .map((entry) {
          final embed = entry.value;
          final source = embed.sourceUrl?.trim();
          final sourcePath = (source == null || source.isEmpty) ? null : source;
          return ComposerAttachment(
            id: embed.attachmentId,
            type: ComposerAttachmentType.image,
            uploadState: ComposerUploadState.pending,
            label: embed.label,
            localPath: sourcePath,
            thumbnailUrl: sourcePath,
          );
        })
        .toList(growable: false);
    final addedVideoAttachments = referencedVideoEmbeds.entries
        .where((entry) => !existingVideoAttachmentIds.contains(entry.key))
        .map((entry) {
          final embed = entry.value;
          final sourceUrl = embed.sourceUrl?.trim();
          final remoteUrl = _looksLikeRemoteMediaUrl(sourceUrl)
              ? sourceUrl
              : null;
          final localPath = remoteUrl == null
              ? _resolveLocalMediaPath(sourceUrl)
              : null;
          return ComposerAttachment(
            id: embed.attachmentId,
            type: ComposerAttachmentType.video,
            uploadState: remoteUrl == null
                ? ComposerUploadState.pending
                : ComposerUploadState.uploaded,
            label: embed.label,
            localPath: localPath,
            remoteUrl: remoteUrl,
            thumbnailUrl: embed.posterUrl,
          );
        })
        .toList(growable: false);

    return <ComposerAttachment>[
      ...synchronizedAttachments,
      ...addedImageAttachments,
      ...addedVideoAttachments,
    ];
  }

  Map<String, BluefishImagePlaceholderEmbedData> _collectReferencedImageEmbeds(
    List<Map<String, dynamic>> deltaJson, {
    required int depth,
  }) {
    final embeds = <String, BluefishImagePlaceholderEmbedData>{};
    if (depth > 6) {
      return embeds;
    }

    for (final operation in deltaJson) {
      final insert = operation['insert'];
      if (insert is! Map) {
        continue;
      }

      if (insert.containsKey(bluefishImagePlaceholderEmbedType)) {
        try {
          final embedData = BluefishImagePlaceholderEmbedData.fromJsonString(
            insert[bluefishImagePlaceholderEmbedType].toString(),
          );
          if (embedData.attachmentId.trim().isNotEmpty) {
            embeds[embedData.attachmentId] = embedData;
          }
        } catch (_) {
          continue;
        }
      }

      if (!insert.containsKey(bluefishDetailsEmbedType)) {
        continue;
      }

      try {
        final detailsData = BluefishDetailsEmbedData.fromJsonString(
          insert[bluefishDetailsEmbedType].toString(),
        );
        embeds.addAll(
          _collectReferencedImageEmbeds(
            detailsData.bodyDeltaJson,
            depth: depth + 1,
          ),
        );
      } catch (_) {
        continue;
      }
    }

    return embeds;
  }

  Map<String, BluefishVideoPlaceholderEmbedData> _collectReferencedVideoEmbeds(
    List<Map<String, dynamic>> deltaJson, {
    required int depth,
  }) {
    final embeds = <String, BluefishVideoPlaceholderEmbedData>{};
    if (depth > 6) {
      return embeds;
    }

    for (final operation in deltaJson) {
      final insert = operation['insert'];
      if (insert is! Map) {
        continue;
      }

      if (insert.containsKey(bluefishVideoPlaceholderEmbedType)) {
        try {
          final embedData = BluefishVideoPlaceholderEmbedData.fromJsonString(
            insert[bluefishVideoPlaceholderEmbedType].toString(),
          );
          if (embedData.attachmentId.trim().isNotEmpty) {
            embeds[embedData.attachmentId] = embedData;
          }
        } catch (_) {
          continue;
        }
      }

      if (!insert.containsKey(bluefishDetailsEmbedType)) {
        continue;
      }

      try {
        final detailsData = BluefishDetailsEmbedData.fromJsonString(
          insert[bluefishDetailsEmbedType].toString(),
        );
        embeds.addAll(
          _collectReferencedVideoEmbeds(
            detailsData.bodyDeltaJson,
            depth: depth + 1,
          ),
        );
      } catch (_) {
        continue;
      }
    }

    return embeds;
  }

  bool _removeImagePlaceholderFromDetailsEmbeds(String attachmentId) {
    final deltaJson = _serializeControllerDelta();
    var offset = 0;
    final updates = <({int offset, BluefishDetailsEmbedData data})>[];

    for (final operation in deltaJson) {
      final insert = operation['insert'];
      if (insert is String) {
        offset += insert.length;
        continue;
      }

      if (insert is! Map || !insert.containsKey(bluefishDetailsEmbedType)) {
        offset += 1;
        continue;
      }

      try {
        final detailsData = BluefishDetailsEmbedData.fromJsonString(
          insert[bluefishDetailsEmbedType].toString(),
        );
        final filteredBodyDelta = <Map<String, dynamic>>[];
        var removed = false;

        for (final bodyOperation in detailsData.bodyDeltaJson) {
          final bodyInsert = bodyOperation['insert'];
          if (bodyInsert is Map &&
              bodyInsert.containsKey(bluefishImagePlaceholderEmbedType)) {
            try {
              final imageData =
                  BluefishImagePlaceholderEmbedData.fromJsonString(
                    bodyInsert[bluefishImagePlaceholderEmbedType].toString(),
                  );
              if (imageData.attachmentId == attachmentId) {
                removed = true;
                continue;
              }
            } catch (_) {
              // Keep malformed embed operations untouched.
            }
          }

          filteredBodyDelta.add(
            Map<String, dynamic>.from(
              jsonDecode(jsonEncode(bodyOperation)) as Map,
            ),
          );
        }

        if (!removed) {
          offset += 1;
          continue;
        }

        if (filteredBodyDelta.isEmpty ||
            filteredBodyDelta.last['insert'] != '\n') {
          filteredBodyDelta.add(const <String, dynamic>{'insert': '\n'});
        }

        updates.add((
          offset: offset,
          data: detailsData.copyWith(bodyDeltaJson: filteredBodyDelta),
        ));
      } catch (_) {
        // Ignore malformed details embeds while cleaning image placeholders.
      }

      offset += 1;
    }

    if (updates.isEmpty) {
      return false;
    }

    _isApplyingProgrammaticRichTextUpdate = true;
    try {
      for (final update in updates) {
        _controller.replaceText(
          update.offset,
          1,
          BluefishDetailsEmbed(update.data),
          TextSelection.collapsed(offset: update.offset + 1),
        );
      }
    } finally {
      _isApplyingProgrammaticRichTextUpdate = false;
    }

    _handleRichTextChanged();
    return true;
  }

  void _updateVideoPlaceholderEmbed(
    String attachmentId,
    BluefishVideoPlaceholderEmbedData Function(
      BluefishVideoPlaceholderEmbedData current,
    )
    updater,
  ) {
    final deltaJson = _serializeControllerDelta();
    final offset = _findVideoPlaceholderOffsetByAttachmentId(
      deltaJson,
      attachmentId,
    );
    if (offset == null) {
      return;
    }

    final operation = deltaJson.firstWhere((element) {
      final insert = element['insert'];
      if (insert is! Map) {
        return false;
      }
      if (!insert.containsKey(bluefishVideoPlaceholderEmbedType)) {
        return false;
      }
      final embed = BluefishVideoPlaceholderEmbedData.fromJsonString(
        insert[bluefishVideoPlaceholderEmbedType].toString(),
      );
      return embed.attachmentId == attachmentId;
    });
    final current = BluefishVideoPlaceholderEmbedData.fromJsonString(
      (operation['insert']
              as Map<String, dynamic>)[bluefishVideoPlaceholderEmbedType]
          .toString(),
    );
    _replaceEmbed(offset, BluefishVideoPlaceholderEmbed(updater(current)));
  }

  int? _findImagePlaceholderOffsetByAttachmentId(
    List<Map<String, dynamic>> deltaJson,
    String attachmentId,
  ) {
    var offset = 0;
    for (final operation in deltaJson) {
      final insert = operation['insert'];
      if (insert is String) {
        offset += insert.length;
        continue;
      }

      if (insert is Map &&
          insert.containsKey(bluefishImagePlaceholderEmbedType)) {
        final embedData = BluefishImagePlaceholderEmbedData.fromJsonString(
          insert[bluefishImagePlaceholderEmbedType].toString(),
        );
        if (embedData.attachmentId == attachmentId) {
          return offset;
        }
      }

      offset += 1;
    }
    return null;
  }

  int? _findVideoPlaceholderOffsetByAttachmentId(
    List<Map<String, dynamic>> deltaJson,
    String attachmentId,
  ) {
    var offset = 0;
    for (final operation in deltaJson) {
      final insert = operation['insert'];
      if (insert is String) {
        offset += insert.length;
        continue;
      }

      if (insert is Map &&
          insert.containsKey(bluefishVideoPlaceholderEmbedType)) {
        final embedData = BluefishVideoPlaceholderEmbedData.fromJsonString(
          insert[bluefishVideoPlaceholderEmbedType].toString(),
        );
        if (embedData.attachmentId == attachmentId) {
          return offset;
        }
      }

      offset += 1;
    }
    return null;
  }

  ComposerAttachment? _findAttachmentById(String attachmentId) {
    for (final attachment in _content.attachments) {
      if (attachment.id == attachmentId) {
        return attachment;
      }
    }
    return null;
  }

  void _replaceAttachmentForSubmit(
    ComposerAttachment nextAttachment, {
    bool notify = true,
  }) {
    var changed = false;
    final nextAttachments = _content.attachments
        .map((attachment) {
          if (attachment.id != nextAttachment.id) {
            return attachment;
          }
          changed = true;
          return nextAttachment;
        })
        .toList(growable: false);

    if (!changed) {
      return;
    }

    _content = _content.copyWith(
      attachments: nextAttachments,
      clearBodyHtml: true,
    );
    if (notify && !_isDisposed) {
      notifyListeners();
    }
  }

  ComposerAttachment _rebuildAttachment(
    ComposerAttachment attachment, {
    required ComposerUploadState uploadState,
    String? remoteUrl,
    double? progress,
    String? errorMessage,
  }) {
    return ComposerAttachment(
      id: attachment.id,
      type: attachment.type,
      uploadState: uploadState,
      label: attachment.label,
      localPath: attachment.localPath,
      remoteUrl: remoteUrl ?? attachment.remoteUrl,
      thumbnailUrl: attachment.thumbnailUrl,
      duration: attachment.duration,
      bytes: attachment.bytes,
      progress: progress ?? attachment.progress,
      errorMessage: errorMessage,
    );
  }

  String? _resolveVideoPreviewSourceUrl(ComposerAttachment attachment) {
    final localPath = attachment.localPath?.trim();
    if (localPath != null && localPath.isNotEmpty) {
      return localPath;
    }

    final signedRemoteUrl = attachment.signedRemoteUrl?.trim();
    if (signedRemoteUrl != null && signedRemoteUrl.isNotEmpty) {
      return signedRemoteUrl;
    }

    final remoteUrl = attachment.remoteUrl?.trim();
    if (remoteUrl != null && remoteUrl.isNotEmpty) {
      return remoteUrl;
    }

    return null;
  }

  String? _resolveVideoPreviewPosterUrl(ComposerAttachment attachment) {
    final thumbnailUrl = attachment.thumbnailUrl?.trim();
    if (thumbnailUrl != null && thumbnailUrl.isNotEmpty) {
      return thumbnailUrl;
    }
    return null;
  }

  String? _resolveLocalMediaPath(String? sourceUrl) {
    final normalized = sourceUrl?.trim();
    if (normalized == null || normalized.isEmpty) {
      return null;
    }
    return _looksLikeRemoteMediaUrl(normalized) ? null : normalized;
  }

  bool _looksLikeRemoteMediaUrl(String? sourceUrl) {
    final normalized = sourceUrl?.trim();
    if (normalized == null || normalized.isEmpty) {
      return false;
    }

    final uri = Uri.tryParse(normalized);
    final scheme = uri?.scheme.toLowerCase();
    return scheme == 'http' ||
        scheme == 'https' ||
        scheme == 'data' ||
        scheme == 'blob';
  }

  void _reloadController() {
    _isApplyingProgrammaticRichTextUpdate = true;
    _controller.document = _documentFromDeltaJson(_content.deltaJson);
    _controller.updateSelection(
      TextSelection.collapsed(
        offset: (_controller.document.length - 1).clamp(
          0,
          _controller.document.length,
        ),
      ),
      quill.ChangeSource.local,
    );
    _isApplyingProgrammaticRichTextUpdate = false;
  }

  quill.Document _documentFromDeltaJson(List<Map<String, dynamic>> deltaJson) {
    try {
      return quill.Document.fromJson(deltaJson);
    } catch (_) {
      return quill.Document();
    }
  }

  List<Map<String, dynamic>> _serializeControllerDelta() {
    final rawJson = _controller.document.toDelta().toJson();
    return (jsonDecode(jsonEncode(rawJson)) as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList(growable: false);
  }

  String _contentSignature(RichTextComposerContent content) {
    return jsonEncode(<String, Object?>{
      'deltaJson': content.deltaJson,
      'attachments': jsonDecode(_attachmentSignature(content.attachments)),
      'bodyHtml': content.bodyHtml,
    });
  }

  String _deltaSignature(List<Map<String, dynamic>> deltaJson) {
    return jsonEncode(deltaJson);
  }

  String _attachmentSignature(List<ComposerAttachment> attachments) {
    return jsonEncode(
      attachments
          .map(
            (attachment) => <String, Object?>{
              'id': attachment.id,
              'type': attachment.type.name,
              'state': attachment.uploadState.name,
              'label': attachment.label,
              'localPath': attachment.localPath,
              'remoteUrl': attachment.remoteUrl,
              'thumbnailUrl': attachment.thumbnailUrl,
              'durationMs': attachment.duration?.inMilliseconds,
              'bytes': attachment.bytes,
              'progress': attachment.progress,
              'errorMessage': attachment.errorMessage,
            },
          )
          .toList(growable: false),
    );
  }

  String _createComposerId(String prefix) {
    _composerIdCounter += 1;
    return '$prefix-${DateTime.now().microsecondsSinceEpoch}-$_composerIdCounter';
  }

  @override
  void dispose() {
    _isDisposed = true;
    _controller
      ..removeListener(_handleRichTextChanged)
      ..dispose();
    super.dispose();
  }
}

int _composerIdCounter = 0;
