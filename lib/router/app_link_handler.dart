import 'dart:async';

import 'package:bluefish/models/author_identity.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'app_route_contracts.dart';

class HupuAppLinkParser {
  HupuAppLinkParser._();

  static final RegExp _threadPathPattern = RegExp(
    r'^/?(\d+)(?:_(\d+))?(?:-(\d+))?\.html$',
    caseSensitive: false,
  );
  static final RegExp _mobileSharePathPattern = RegExp(
    r'^/?bbs-share/(\d+)\.html$',
    caseSensitive: false,
  );
  static final RegExp _hostWithoutSchemePattern = RegExp(
    r'^(?:bbs|my|m)\.hupu\.com(?::\d+)?(?:/|$)',
    caseSensitive: false,
  );

  static String? tryParseLocation(String? rawUrl) {
    final uri = _normalizeUri(rawUrl);
    if (uri == null) {
      return null;
    }

    final normalizedHost = uri.host.toLowerCase();
    if (normalizedHost == 'bbs.hupu.com') {
      return _tryParseBbsLocation(uri);
    }
    if (normalizedHost == 'm.hupu.com') {
      return _tryParseMobileShareLocation(uri);
    }
    if (normalizedHost == 'my.hupu.com') {
      return _tryParseUserHomeLocation(uri);
    }

    return null;
  }

  static Uri? _normalizeUri(String? rawUrl) {
    final trimmed = rawUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }

    var candidate = trimmed;
    if (candidate.startsWith('//')) {
      candidate = 'https:$candidate';
    } else if (_hostWithoutSchemePattern.hasMatch(candidate)) {
      candidate = 'https://$candidate';
    } else if (candidate.startsWith('/')) {
      candidate = 'https://bbs.hupu.com$candidate';
    } else if (_threadPathPattern.hasMatch(candidate)) {
      candidate = 'https://bbs.hupu.com/$candidate';
    }

    final uri = Uri.tryParse(candidate);
    if (uri == null) {
      return null;
    }

    final normalizedScheme = uri.scheme.toLowerCase();
    if (normalizedScheme.isNotEmpty &&
        normalizedScheme != 'http' &&
        normalizedScheme != 'https') {
      return null;
    }

    return uri;
  }

  static String? _tryParseBbsLocation(Uri uri) {
    final threadMatch = _threadPathPattern.firstMatch(uri.path);
    if (threadMatch != null) {
      final tid = threadMatch.group(1);
      if (tid == null || tid.isEmpty) {
        return null;
      }

      final authorIdentity = _parseAuthorIdentity(threadMatch.group(2));
      if (threadMatch.group(2) != null && authorIdentity == null) {
        return null;
      }

      final pathPage = AppRoutes.parsePositiveInt(threadMatch.group(3));
      final queryPage = AppRoutes.parseThreadPage(
        uri.queryParameters[AppRoutes.threadPageQueryParameter],
      );
      final onlyEuid = authorIdentity?.kind == AuthorIdentityKind.euid
          ? authorIdentity?.id
          : null;
      final onlyPuid = authorIdentity?.kind == AuthorIdentityKind.puid
          ? authorIdentity?.id
          : null;

      return AppRoutes.threadDetailLocation(
        tid: tid,
        page: pathPage ?? queryPage,
        onlyEuid: onlyEuid,
        onlyPuid: onlyPuid,
      );
    }

    final pathSegments = uri.pathSegments;
    if (pathSegments.length >= 3 &&
        pathSegments.first.toLowerCase() == 'reply') {
      final tid = pathSegments[2].trim();
      if (tid.isEmpty) {
        return null;
      }

      return AppRoutes.threadDetailLocation(
        tid: tid,
        targetPid: AppRoutes.parseThreadTargetPid(
          uri.queryParameters['quoteId'] ??
              uri.queryParameters[AppRoutes.threadTargetPidQueryParameter],
        ),
      );
    }

    return null;
  }

  static String? _tryParseUserHomeLocation(Uri uri) {
    final pathSegments = uri.pathSegments;
    if (pathSegments.isEmpty) {
      return null;
    }

    final userId = pathSegments.first.trim();
    if (AppRoutes.parseUserHomeIdentity(userId) == null) {
      return null;
    }

    return AppRoutes.userHomeLocation(userId: userId);
  }

  static String? _tryParseMobileShareLocation(Uri uri) {
    final mobileShareMatch = _mobileSharePathPattern.firstMatch(uri.path);
    if (mobileShareMatch == null) {
      return null;
    }

    final tid = mobileShareMatch.group(1)?.trim();
    if (tid == null || tid.isEmpty) {
      return null;
    }

    return AppRoutes.threadDetailLocation(tid: tid);
  }

  static AuthorIdentity? _parseAuthorIdentity(String? rawValue) {
    final normalized = rawValue?.trim();
    if (normalized == null || normalized.isEmpty) {
      return null;
    }

    return AuthorIdentity.infer(normalized);
  }
}

Future<bool> handleSupportedAppLinkTap(
  BuildContext context,
  String rawUrl,
) async {
  final location = HupuAppLinkParser.tryParseLocation(rawUrl);
  if (location == null) {
    return false;
  }

  final router = GoRouter.maybeOf(context);
  if (router == null) {
    return false;
  }

  try {
    unawaited(router.push<Object?>(location));
    return true;
  } catch (error, stackTrace) {
    debugPrint('Failed to navigate supported app link "$rawUrl": $error');
    debugPrintStack(stackTrace: stackTrace);
    return false;
  }
}
