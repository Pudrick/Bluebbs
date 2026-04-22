import 'dart:async';

import 'package:bluefish/models/vote.dart';
import 'package:bluefish/services/vote/vote_service.dart';
import 'package:bluefish/utils/floating_snack_bar.dart';
import 'package:bluefish/widgets/html/vote/dual_image_vote_widget.dart';
import 'package:bluefish/widgets/html/vote/no_image_vote_widget.dart';
import 'package:bluefish/widgets/html/vote/vote_card_shell.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class VoteWidget extends StatefulWidget {
  final int voteId;
  final VoteService? voteService;

  const VoteWidget({super.key, required this.voteId, this.voteService});

  @override
  State<VoteWidget> createState() => _VoteWidgetState();
}

class _VoteWidgetState extends State<VoteWidget> {
  Vote? _vote;
  Object? _loadError;
  bool _isLoading = true;
  bool _isSubmitting = false;

  VoteService get _voteService =>
      widget.voteService ?? context.read<VoteService>();

  @override
  void initState() {
    super.initState();
    unawaited(_loadVote());
  }

  @override
  void didUpdateWidget(covariant VoteWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.voteId != widget.voteId ||
        oldWidget.voteService != widget.voteService) {
      _vote = null;
      _loadError = null;
      _isLoading = true;
      _isSubmitting = false;
      unawaited(_loadVote());
    }
  }

  Future<void> _loadVote() async {
    try {
      final vote = await _voteService.getVote(widget.voteId);
      if (!mounted) {
        return;
      }

      setState(() {
        _vote = vote;
        _loadError = null;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _loadError = error;
        _isLoading = false;
      });
    }
  }

  void _retry() {
    setState(() {
      _vote = null;
      _loadError = null;
      _isLoading = true;
    });
    unawaited(_loadVote());
  }

  Future<void> _submitVote(List<int> selectedOptionSorts) async {
    if (_isSubmitting) {
      return;
    }

    setState(() {
      _isSubmitting = true;
    });

    try {
      final vote = await _voteService.voteFor(
        widget.voteId,
        selectedOptionSorts,
      );
      if (!mounted) {
        return;
      }

      setState(() {
        _vote = vote;
      });
    } on VoteActionException catch (error) {
      if (mounted) {
        showFloatingSnackBar(context, error.message);
      }
    } catch (_) {
      if (mounted) {
        showFloatingSnackBar(context, '投票失败，请稍后重试。');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  Future<void> _cancelVote() async {
    if (_isSubmitting) {
      return;
    }

    setState(() {
      _isSubmitting = true;
    });

    try {
      final vote = await _voteService.cancelVote(widget.voteId);
      if (!mounted) {
        return;
      }

      setState(() {
        _vote = vote;
      });
    } on VoteActionException catch (error) {
      if (mounted) {
        showFloatingSnackBar(context, error.message);
      }
    } catch (_) {
      if (mounted) {
        showFloatingSnackBar(context, '取消投票失败，请稍后重试。');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading && _vote == null) {
      return const _VoteLoadingCard();
    }

    final vote = _vote;
    if (vote == null) {
      if (_loadError != null) {
        return _VoteLoadError(onRetry: _retry);
      }

      return const SizedBox.shrink();
    }

    if (vote.isDualImageLayout) {
      return DualImageVoteWidget(
        vote: vote,
        isSubmitting: _isSubmitting,
        onSubmit: _submitVote,
        onCancel: vote.canCancelVote ? _cancelVote : null,
      );
    }

    return NoImageVoteWidget(
      vote: vote,
      isSubmitting: _isSubmitting,
      onSubmit: _submitVote,
      onCancel: vote.canCancelVote ? _cancelVote : null,
    );
  }
}

class _VoteLoadError extends StatelessWidget {
  final VoidCallback onRetry;

  const _VoteLoadError({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return VoteCardShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.error_outline_rounded, color: colorScheme.error),
              const SizedBox(width: 8),
              Text(
                '投票加载失败',
                style: textTheme.titleMedium?.copyWith(
                  color: colorScheme.error,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '网络状态不稳定时可能会出现这个问题，你可以稍后再试一次。',
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('重试'),
          ),
        ],
      ),
    );
  }
}

class _VoteLoadingCard extends StatelessWidget {
  const _VoteLoadingCard();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return VoteCardShell(
      child: Row(
        children: [
          const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
          const SizedBox(width: 12),
          Text(
            '正在加载投票内容',
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
