import 'dart:async';
import 'dart:math' as math;

import 'package:bluefish/models/private_message/private_message_detail.dart';
import 'package:bluefish/router/app_routes.dart';
import 'package:bluefish/services/composer/composer_image_upload_service.dart';
import 'package:bluefish/services/private_message/private_message_send_service.dart';
import 'package:bluefish/utils/floating_snack_bar.dart';
import 'package:bluefish/viewModels/private_message_detail_view_model.dart';
import 'package:bluefish/widgets/private_message/detail/private_message_detail_bubble.dart';
import 'package:bluefish/widgets/private_message/detail/private_message_detail_header.dart';
import 'package:bluefish/widgets/private_message/detail/private_message_detail_status.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class PrivateMessageDetailWidget extends StatefulWidget {
  final String? initialTitle;
  final String? initialAvatarUrl;
  final double bottomInset;

  const PrivateMessageDetailWidget({
    super.key,
    this.initialTitle,
    this.initialAvatarUrl,
    this.bottomInset = 24,
  });

  @override
  State<PrivateMessageDetailWidget> createState() =>
      _PrivateMessageDetailWidgetState();
}

class _PrivateMessageDetailWidgetState
    extends State<PrivateMessageDetailWidget> {
  static const double _loadMoreTriggerDistance = 80;
  static const double _composerSnackBarMaxWidth = 360;

  final ScrollController _scrollController = ScrollController();
  final TextEditingController _composerController = TextEditingController();
  final FocusNode _composerFocusNode = FocusNode();

  bool _didInitialScrollToLatest = false;
  bool _pendingInitialScroll = false;
  bool _isLoadingOlder = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _composerController.dispose();
    _composerFocusNode.dispose();
    super.dispose();
  }

  void _onScroll() {
    final viewModel = context.read<PrivateMessageDetailViewModel>();
    _maybeLoadMoreOnTop(viewModel);
  }

  void _maybeLoadMoreOnTop(PrivateMessageDetailViewModel viewModel) {
    if (!_scrollController.hasClients ||
        _isLoadingOlder ||
        viewModel.isLoading ||
        !viewModel.hasNextPage ||
        viewModel.messages.isEmpty) {
      return;
    }

    if (_scrollController.position.pixels <= _loadMoreTriggerDistance) {
      _loadMorePreservingScroll(viewModel);
    }
  }

  Future<void> _loadMorePreservingScroll(
    PrivateMessageDetailViewModel viewModel,
  ) async {
    if (_isLoadingOlder || !_scrollController.hasClients) {
      return;
    }

    final oldPixels = _scrollController.position.pixels;
    final oldMaxScrollExtent = _scrollController.position.maxScrollExtent;

    setState(() {
      _isLoadingOlder = true;
    });

    try {
      await viewModel.loadMore();
    } finally {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }

        if (_scrollController.hasClients) {
          final newMaxScrollExtent = _scrollController.position.maxScrollExtent;
          final scrollDelta = newMaxScrollExtent - oldMaxScrollExtent;
          final targetOffset = (oldPixels + math.max(0, scrollDelta)).clamp(
            0.0,
            _scrollController.position.maxScrollExtent,
          );
          _scrollController.jumpTo(targetOffset);
        }

        if (mounted) {
          setState(() {
            _isLoadingOlder = false;
          });
        }
      });
    }
  }

  void _scheduleInitialScrollToLatest() {
    if (_didInitialScrollToLatest || _pendingInitialScroll) {
      return;
    }

    _pendingInitialScroll = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pendingInitialScroll = false;

      if (!mounted || !_scrollController.hasClients) {
        return;
      }

      _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      _didInitialScrollToLatest = true;
    });
  }

  void _scheduleScrollToLatest({bool animated = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) {
        return;
      }

      final targetOffset = _scrollController.position.maxScrollExtent;
      if (animated) {
        unawaited(
          _scrollController.animateTo(
            targetOffset,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
          ),
        );
        return;
      }

      _scrollController.jumpTo(targetOffset);
    });
  }

  void _showComposerSnackBar(String message) {
    showFloatingSnackBar(context, message, maxWidth: _composerSnackBarMaxWidth);
  }

  Future<void> _handleSendText(PrivateMessageDetailViewModel viewModel) async {
    final content = _composerController.text.trim();
    if (content.isEmpty || viewModel.isSending) {
      return;
    }

    try {
      final sent = await viewModel.sendText(content);
      if (!mounted || !sent) {
        return;
      }

      _composerController.clear();
      setState(() {});
      _scheduleScrollToLatest();
      _composerFocusNode.requestFocus();
    } on PrivateMessageSendException catch (error) {
      if (!mounted) {
        return;
      }
      _showComposerSnackBar(error.message);
    } catch (_) {
      if (!mounted) {
        return;
      }
      _showComposerSnackBar('私信发送失败，请稍后重试。');
    }
  }

  Future<void> _handleSendImage(PrivateMessageDetailViewModel viewModel) async {
    if (viewModel.isSending) {
      return;
    }

    try {
      final sent = await viewModel.pickImageAndSend();
      if (!mounted || !sent) {
        return;
      }

      _scheduleScrollToLatest();
    } on ComposerImageUploadException catch (error) {
      if (!mounted) {
        return;
      }
      _showComposerSnackBar(error.message);
    } on PrivateMessageSendException catch (error) {
      if (!mounted) {
        return;
      }
      _showComposerSnackBar(error.message);
    } catch (_) {
      if (!mounted) {
        return;
      }
      _showComposerSnackBar('图片发送失败，请稍后重试。');
    }
  }

  List<SinglePrivateMessage> _orderedMessages(
    List<SinglePrivateMessage> messages,
  ) {
    final ordered = List<SinglePrivateMessage>.of(messages);
    ordered.sort((left, right) {
      final compareTime = left.createTime.compareTo(right.createTime);
      if (compareTime != 0) {
        return compareTime;
      }
      return left.pmid.compareTo(right.pmid);
    });
    return ordered;
  }

  List<_ConversationEntry> _buildEntries(List<SinglePrivateMessage> messages) {
    final entries = <_ConversationEntry>[];
    DateTime? currentDay;

    for (final message in messages) {
      final messageDay = DateUtils.dateOnly(message.createTime);
      if (currentDay == null || currentDay != messageDay) {
        currentDay = messageDay;
        entries.add(_DateDividerEntry(date: messageDay));
      }
      entries.add(_MessageEntry(message: message));
    }

    return entries;
  }

  SinglePrivateMessage? _resolveCounterpart(
    PrivateMessageDetailViewModel viewModel,
    List<SinglePrivateMessage> orderedMessages,
  ) {
    final loginPuid = viewModel.loginPuid;
    if (loginPuid != null) {
      for (final message in orderedMessages.reversed) {
        if (message.puid != loginPuid) {
          return message;
        }
      }
    }

    if (orderedMessages.isNotEmpty) {
      return orderedMessages.last;
    }

    return null;
  }

  double _conversationHeaderHeight(
    BuildContext context,
    PrivateMessageDetailViewModel viewModel,
  ) {
    final badgeCount = <bool>[
      viewModel.isSystem,
      viewModel.unread,
      viewModel.isBanned,
    ].where((isVisible) => isVisible).length;
    final baseHeight = switch (badgeCount) {
      0 => 92.0,
      1 => 122.0,
      _ => 160.0,
    };
    final textScaleFactor = MediaQuery.textScalerOf(context).scale(1);
    final extraTextHeight = math.max(0.0, textScaleFactor - 1) * 24;

    return baseHeight + extraTextHeight;
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<PrivateMessageDetailViewModel>();
    final orderedMessages = _orderedMessages(viewModel.messages);
    final counterpart = _resolveCounterpart(viewModel, orderedMessages);
    final conversationEntries = _buildEntries(orderedMessages);
    final isInitialLoading = viewModel.isLoading && orderedMessages.isEmpty;
    final canSend = viewModel.canSend;
    final showComposerBanner = viewModel.hasLoaded && !canSend;

    if (orderedMessages.isNotEmpty) {
      _scheduleInitialScrollToLatest();
    }

    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: viewModel.refresh,
            child: CustomScrollView(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPersistentHeader(
                  pinned: true,
                  delegate: PrivateMessageHeaderDelegate(
                    height: _conversationHeaderHeight(context, viewModel),
                    child: PrivateMessageConversationHeader(
                      title:
                          counterpart?.nickName ??
                          widget.initialTitle ??
                          (viewModel.isSystem ? '系统消息' : '私信详情'),
                      avatarUrl:
                          counterpart?.avatarUrlStr ?? widget.initialAvatarUrl,
                      onAvatarTap: viewModel.isSystem
                          ? null
                          : () => context.pushUserHome(puid: viewModel.puid),
                      totalMessages:
                          viewModel.pageInfo?.totalMessagesNum ??
                          orderedMessages.length,
                      interval: viewModel.interval,
                      isSystem: viewModel.isSystem,
                      unread: viewModel.unread,
                      isBanned: viewModel.isBanned,
                      onBackPressed: () => context.popOrGoMessages(
                        tab: MentionTab.privateMessage,
                      ),
                    ),
                  ),
                ),
                if (isInitialLoading)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(child: CircularProgressIndicator()),
                  )
                else ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: PrivateMessageHistoryStatusCard(
                        loadedCount: orderedMessages.length,
                        totalCount:
                            viewModel.pageInfo?.totalMessagesNum ??
                            orderedMessages.length,
                        hasNextPage: viewModel.hasNextPage,
                        isLoadingOlder: _isLoadingOlder,
                      ),
                    ),
                  ),
                  if (orderedMessages.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: PrivateMessageEmptyConversationState(
                        isSystem: viewModel.isSystem,
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate((context, index) {
                          final entry = conversationEntries[index];
                          return switch (entry) {
                            _DateDividerEntry() =>
                              PrivateMessageConversationDateDivider(
                                date: entry.date,
                              ),
                            _MessageEntry() => PrivateMessageBubble(
                              message: entry.message,
                              loginPuid: viewModel.loginPuid,
                              onAvatarTap:
                                  viewModel.isSystem ||
                                      entry.message.puid == viewModel.loginPuid
                                  ? null
                                  : () => context.pushUserHome(
                                      puid: entry.message.puid,
                                    ),
                            ),
                          };
                        }, childCount: conversationEntries.length),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
        if (showComposerBanner)
          _PrivateMessageComposerUnavailableBanner(
            bottomInset: widget.bottomInset,
            message: viewModel.isSystem ? '系统消息暂不支持回复。' : '当前会话不可发信。',
          )
        else if (canSend)
          _PrivateMessageComposerBar(
            controller: _composerController,
            focusNode: _composerFocusNode,
            bottomInset: widget.bottomInset,
            isSendingText: viewModel.isSendingText,
            isSendingImage: viewModel.isSendingImage,
            isBusy: viewModel.isSending,
            onChanged: () => setState(() {}),
            onSendText: () => _handleSendText(viewModel),
            onSendImage: () => _handleSendImage(viewModel),
          ),
      ],
    );
  }
}

class _PrivateMessageComposerBar extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final double bottomInset;
  final bool isSendingText;
  final bool isSendingImage;
  final bool isBusy;
  final VoidCallback onChanged;
  final Future<void> Function() onSendText;
  final Future<void> Function() onSendImage;

  const _PrivateMessageComposerBar({
    required this.controller,
    required this.focusNode,
    required this.bottomInset,
    required this.isSendingText,
    required this.isSendingImage,
    required this.isBusy,
    required this.onChanged,
    required this.onSendText,
    required this.onSendImage,
  });

  bool get _hasTextDraft => controller.text.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Material(
      color: colorScheme.surface,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(12, 10, 12, math.max(bottomInset, 12)),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton(
                    onPressed: isBusy ? null : () => unawaited(onSendImage()),
                    tooltip: '发送图片',
                    visualDensity: VisualDensity.compact,
                    icon: isSendingImage
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colorScheme.primary,
                            ),
                          )
                        : const Icon(Icons.image_outlined),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: controller,
                      focusNode: focusNode,
                      enabled: !isBusy,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.newline,
                      onChanged: (_) => onChanged(),
                      decoration: const InputDecoration(
                        hintText: '输入私信内容',
                        isDense: true,
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: isBusy || !_hasTextDraft
                        ? null
                        : () => unawaited(onSendText()),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(72, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                    ),
                    child: isSendingText
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colorScheme.onPrimary,
                            ),
                          )
                        : const Text('发送'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PrivateMessageComposerUnavailableBanner extends StatelessWidget {
  final String message;
  final double bottomInset;

  const _PrivateMessageComposerUnavailableBanner({
    required this.message,
    required this.bottomInset,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Material(
      color: colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, math.max(bottomInset, 12)),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 18,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    message,
                    style: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

sealed class _ConversationEntry {
  const _ConversationEntry();
}

class _DateDividerEntry extends _ConversationEntry {
  final DateTime date;

  const _DateDividerEntry({required this.date});
}

class _MessageEntry extends _ConversationEntry {
  final SinglePrivateMessage message;

  const _MessageEntry({required this.message});
}
