import 'package:bluefish/models/private_message/private_message_detail.dart';
import 'package:bluefish/models/composer/composer_attachment.dart';
import 'package:bluefish/services/composer/composer_image_picker_service.dart';
import 'package:bluefish/services/composer/composer_image_upload_service.dart';
import 'package:bluefish/services/private_message/private_message_detail_service.dart';
import 'package:bluefish/services/private_message/private_message_send_service.dart';
import 'package:flutter/foundation.dart';

enum PrivateMessageSendOperation { none, text, image }

class PrivateMessageDetailViewModel extends ChangeNotifier {
  static const int defaultPageSize = 10;

  final PrivateMessageDetailService _service;
  final PrivateMessageSendService? _sendService;
  final ComposerImagePickerService _imagePickerService;
  final ComposerImageUploadService? _imageUploadService;
  final int puid;
  final int pageSize;
  final bool prependHistoryOnLoadMore;

  PrivateMessageDetailViewModel({
    required this.puid,
    required PrivateMessageDetailService service,
    PrivateMessageSendService? sendService,
    ComposerImagePickerService? imagePickerService,
    ComposerImageUploadService? imageUploadService,
    this.pageSize = defaultPageSize,
    this.prependHistoryOnLoadMore = true,
  }) : _service = service,
       _sendService = sendService,
       _imagePickerService =
           imagePickerService ?? DeviceComposerImagePickerService(),
       _imageUploadService = imageUploadService;

  PrivateMessageDetail? _data;
  PrivateMessageDetail? get data => _data;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  PrivateMessageSendOperation _sendOperation = PrivateMessageSendOperation.none;
  bool get isSending => _sendOperation != PrivateMessageSendOperation.none;
  bool get isSendingText => _sendOperation == PrivateMessageSendOperation.text;
  bool get isSendingImage =>
      _sendOperation == PrivateMessageSendOperation.image;

  bool _isLastPage = false;
  bool get isLastPage => _isLastPage;
  bool get hasNextPage => !_isLastPage;

  int _nextPage = 1;
  int get nextPage => _nextPage;

  List<SinglePrivateMessage> get messages =>
      _data?.messages ?? const <SinglePrivateMessage>[];

  PrivateMessagePageInfo? get pageInfo => _data?.pageInfo;

  bool get isSystem => _data?.isSystem ?? false;
  bool get unread => _data?.unread ?? false;
  bool get isBanned => _data?.isBanned ?? false;
  int? get loginPuid => _data?.loginPuid;
  int? get interval => _data?.interval;
  bool get hasLoaded => _data != null;
  bool get canSend => hasLoaded && !isSystem && !isBanned;

  Future<void> init() async {
    await refresh();
  }

  Future<void> refresh() async {
    if (_isLoading) return;
    await _fetchPage(pageNum: 1, reset: true);
  }

  Future<void> loadMore() async {
    if (_isLoading || _isLastPage) return;
    await _fetchPage(pageNum: _nextPage, reset: false);
  }

  Future<bool> sendText(String rawContent) async {
    final normalizedContent = rawContent.trim();
    if (normalizedContent.isEmpty) {
      throw const PrivateMessageSendException('请输入私信内容。');
    }

    return _submitOutgoingContent(
      operation: PrivateMessageSendOperation.text,
      content: normalizedContent,
    );
  }

  Future<bool> pickImageAndSend() async {
    final uploadService = _imageUploadService;
    if (uploadService == null) {
      throw const ComposerImageUploadException('图片上传服务未配置。');
    }

    if (isSending) {
      return false;
    }

    _sendOperation = PrivateMessageSendOperation.image;
    notifyListeners();

    try {
      _ensureSendAvailable();

      final pickedImage = await _imagePickerService.pickImage();
      if (pickedImage == null) {
        return false;
      }

      final attachment = ComposerAttachment(
        id: 'private-message-image-${DateTime.now().microsecondsSinceEpoch}',
        type: ComposerAttachmentType.image,
        uploadState: ComposerUploadState.pending,
        label: pickedImage.name,
        localPath: pickedImage.path,
        bytes: pickedImage.bytes,
      );
      final uploadedAttachment = await uploadService.uploadImage(attachment);
      final remoteUrl = uploadedAttachment.remoteUrl?.trim();
      if (remoteUrl == null || remoteUrl.isEmpty) {
        throw const ComposerImageUploadException('图片上传未返回可用地址。');
      }

      return _sendPreparedContent(
        content: '<img src="${_escapeHtmlAttribute(remoteUrl)}"/>',
      );
    } finally {
      if (_sendOperation == PrivateMessageSendOperation.image) {
        _sendOperation = PrivateMessageSendOperation.none;
        notifyListeners();
      }
    }
  }

  Future<void> _fetchPage({required int pageNum, required bool reset}) async {
    _isLoading = true;
    notifyListeners();

    try {
      final result = await _service.getDetail(
        puid: puid,
        pageNum: pageNum,
        pageSize: pageSize,
      );

      final mergedMessages = reset
          ? result.messages
          : _mergeMessages(messages, result.messages);

      _data = PrivateMessageDetail(
        isSystemInt: result.isSystemInt,
        unReadInt: result.unReadInt,
        isBanInt: result.isBanInt,
        messages: mergedMessages,
        loginPuid: result.loginPuid,
        pageInfo: result.pageInfo,
        interval: result.interval,
      );

      _nextPage = result.pageInfo.nextPage > result.pageInfo.pageNum
          ? result.pageInfo.nextPage
          : result.pageInfo.pageNum + 1;
      _isLastPage = result.pageInfo.isEnd || result.messages.length < pageSize;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  List<SinglePrivateMessage> _mergeMessages(
    List<SinglePrivateMessage> currentMessages,
    List<SinglePrivateMessage> incomingMessages,
  ) {
    // TODO: Confirm the API paging order for pm details.
    // We currently assume loadMore() returns older history pages, so the newly
    // fetched messages are prepended. If the backend returns a different order,
    // switch this merge strategy or normalize by timestamp before rendering.
    final mergedSource = prependHistoryOnLoadMore
        ? [...incomingMessages, ...currentMessages]
        : [...currentMessages, ...incomingMessages];

    final seenPmids = <int>{};
    final mergedMessages = <SinglePrivateMessage>[];

    for (final message in mergedSource) {
      if (seenPmids.add(message.pmid)) {
        mergedMessages.add(message);
      }
    }

    return mergedMessages;
  }

  Future<bool> _submitOutgoingContent({
    required PrivateMessageSendOperation operation,
    required String content,
  }) async {
    if (isSending) {
      return false;
    }

    _sendOperation = operation;
    notifyListeners();

    try {
      return _sendPreparedContent(content: content);
    } finally {
      if (_sendOperation == operation) {
        _sendOperation = PrivateMessageSendOperation.none;
        notifyListeners();
      }
    }
  }

  Future<bool> _sendPreparedContent({required String content}) async {
    _ensureSendAvailable();

    await _sendService!.sendMessage(puid: puid, content: content);

    try {
      await _fetchPage(pageNum: 1, reset: true);
    } catch (_) {
      // Sending succeeded already. Keep the success state even if refreshing
      // the latest conversation snapshot fails.
    }

    return true;
  }

  void _ensureSendAvailable() {
    if (_sendService == null) {
      throw const PrivateMessageSendException('私信发送服务未配置。');
    }
    if (isSystem) {
      throw const PrivateMessageSendException('系统消息暂不支持回复。');
    }
    if (isBanned) {
      throw const PrivateMessageSendException('当前会话不可发信。');
    }
    if (!hasLoaded) {
      throw const PrivateMessageSendException('会话仍在加载中，请稍后再试。');
    }
  }

  String _escapeHtmlAttribute(String value) {
    return value
        .replaceAll('&', '&amp;')
        .replaceAll('"', '&quot;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');
  }
}
