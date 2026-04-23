import 'dart:convert';
import 'dart:io' as io;

import 'package:bluefish/auth/auth_cookie_jar.dart';
import 'package:bluefish/network/api_config.dart';
import 'package:bluefish/services/private_message/private_message_service_helper.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;

final Uri _bbsCommunityBootstrapUri = Uri.parse('https://bbs.hupu.com/');

String _buildCookieHeaderForUri(AuthCookieJar cookieJar, Uri uri) {
  final comparisonInstant = DateTime.now();
  final allCookieHeader = cookieJar.buildAllCookiesHeader(
    now: comparisonInstant,
  );
  var cookieHeader = cookieJar.buildCookieHeaderForUri(
    uri,
    now: comparisonInstant,
  );

  if (cookieHeader.trim().isEmpty && allCookieHeader.trim().isNotEmpty) {
    cookieHeader = allCookieHeader;
  }

  return cookieHeader;
}

class WebLoginCookieStore {
  static const Duration _captureThrottleWindow = Duration(milliseconds: 800);

  static final List<Uri> _defaultCookieProbeUris = <Uri>[
    Uri.parse('https://hupu.com/'),
    Uri.parse('https://passport.hupu.com/'),
    Uri.parse('https://my.hupu.com/'),
    Uri.parse('https://bbs.hupu.com/'),
    Uri.parse('https://www.hupu.com/'),
    Uri.parse('https://m.hupu.com/'),
  ];

  final CookieManager _cookieManager;
  final Map<String, DateTime> _recentCaptureAtByKey = <String, DateTime>{};
  final Set<String> _observedCookieHosts = <String>{};

  AuthCookieJar _capturedCookieJar = AuthCookieJar.empty;
  Future<void> _captureSequence = Future<void>.value();
  int _captureSession = 0;
  bool _captureFrozen = false;

  WebLoginCookieStore({CookieManager? cookieManager})
    : _cookieManager = cookieManager ?? CookieManager.instance();

  List<AuthCookieEntry> get capturedCookies => _capturedCookieJar.cookies;

  void resetSessionCapture() {
    _captureSession += 1;
    _captureFrozen = false;
    _capturedCookieJar = AuthCookieJar.empty;
    _captureSequence = Future<void>.value();
    _recentCaptureAtByKey.clear();
    _observedCookieHosts.clear();
  }

  void freezeCapturedCookies() {
    if (_captureFrozen) {
      return;
    }

    _captureFrozen = true;
  }

  Future<void> captureCookiesForUri(Uri? uri) async {
    if (uri == null) {
      return;
    }

    final scheme = uri.scheme.toLowerCase();
    if ((scheme != 'http' && scheme != 'https') || uri.host.trim().isEmpty) {
      return;
    }
    _recordCookieHost(uri.host);
    if (_captureFrozen) {
      return;
    }

    final captureKey = _captureKeyForUri(uri);
    final now = DateTime.now();
    final lastCaptureAt = _recentCaptureAtByKey[captureKey];
    if (lastCaptureAt != null &&
        now.difference(lastCaptureAt) < _captureThrottleWindow) {
      return;
    }

    _recentCaptureAtByKey[captureKey] = now;
    final captureSession = _captureSession;
    _captureSequence = _captureSequence.then(
      (_) => _captureCookiesForUriInternal(uri, captureSession: captureSession),
    );
    await _captureSequence;
  }

  Future<List<AuthCookieEntry>> getAllCookies() async {
    await _captureSequence;
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.android)) {
      // Android's plugin implementation does not expose getAllCookies();
      // Probe the hosts observed during this short login flow so we can
      // persist the full captured cookie set on platforms without getAllCookies().
      return _collectCookiesByUriProbe(_buildCookieProbeUris());
    }

    try {
      final cookies = await _cookieManager.getAllCookies();
      final mappedCookies = _mapCookies(cookies);
      final mergedCookieJar = AuthCookieJar.fromCookies(<AuthCookieEntry>[
        ..._capturedCookieJar.cookies,
        ...mappedCookies,
      ]);
      return mergedCookieJar.cookies;
    } on UnimplementedError {
      return _collectCookiesByUriProbe(_buildCookieProbeUris());
    }
  }

  Future<void> clearAllCookies() async {
    await _cookieManager.deleteAllCookies();
    resetSessionCapture();
  }

  Future<void> _captureCookiesForUriInternal(
    Uri uri, {
    required int captureSession,
  }) async {
    if (_captureFrozen || _captureSession != captureSession) {
      return;
    }

    try {
      final cookies = await _cookieManager.getCookies(url: WebUri.uri(uri));
      final mappedCookies = _mapCookies(cookies);
      if (_captureFrozen || _captureSession != captureSession) {
        return;
      }

      if (mappedCookies.isEmpty) {
        return;
      }
      _recordCookieHostsFromCookies(mappedCookies);

      _capturedCookieJar = AuthCookieJar.fromCookies(<AuthCookieEntry>[
        ..._capturedCookieJar.cookies,
        ...mappedCookies,
      ]);
    } catch (_) {}
  }

  List<Uri> _buildCookieProbeUris() {
    final hosts = <String>{
      for (final uri in _defaultCookieProbeUris) uri.host.toLowerCase(),
      ..._observedCookieHosts,
    };
    return hosts.map((host) => Uri.https(host, '/')).toList(growable: false);
  }

  Future<List<AuthCookieEntry>> _collectCookiesByUriProbe(
    List<Uri> uris,
  ) async {
    final collected = <AuthCookieEntry>[..._capturedCookieJar.cookies];
    for (final uri in uris) {
      try {
        final cookies = await _cookieManager.getCookies(url: WebUri.uri(uri));
        if (cookies.isEmpty) {
          continue;
        }

        collected.addAll(_mapCookies(cookies));
      } catch (_) {}
    }
    return AuthCookieJar.fromCookies(collected).cookies;
  }

  void _recordCookieHostsFromCookies(List<AuthCookieEntry> cookies) {
    for (final cookie in cookies) {
      _recordCookieHost(cookie.domain);
    }
  }

  void _recordCookieHost(String? rawHost) {
    final normalizedHost = _normalizeCookieHost(rawHost);
    if (normalizedHost == null) {
      return;
    }
    _observedCookieHosts.add(normalizedHost);
  }

  String? _normalizeCookieHost(String? rawHost) {
    final normalizedHost = rawHost?.trim().toLowerCase();
    if (normalizedHost == null || normalizedHost.isEmpty) {
      return null;
    }

    final hostWithoutLeadingDot = normalizedHost.startsWith('.')
        ? normalizedHost.substring(1)
        : normalizedHost;
    if (hostWithoutLeadingDot.isEmpty) {
      return null;
    }

    final probeUri = Uri.tryParse('https://$hostWithoutLeadingDot/');
    final parsedHost = probeUri?.host.toLowerCase();
    if (parsedHost == null ||
        parsedHost.isEmpty ||
        parsedHost != hostWithoutLeadingDot) {
      return null;
    }
    return parsedHost;
  }

  String _captureKeyForUri(Uri uri) {
    final normalizedScheme = uri.scheme.toLowerCase();
    final normalizedHost = uri.host.toLowerCase();
    final portText = uri.hasPort ? ':${uri.port}' : '';
    final normalizedPath = uri.path.trim().isEmpty ? '/' : uri.path;
    return '$normalizedScheme://$normalizedHost$portText$normalizedPath';
  }

  List<AuthCookieEntry> _mapCookies(List<Cookie> cookies) {
    return cookies
        .map(
          (cookie) => AuthCookieEntry(
            name: cookie.name,
            value: '${cookie.value ?? ''}',
            domain: cookie.domain,
            path: cookie.path ?? '/',
            isSecure: cookie.isSecure == true,
            isHttpOnly: cookie.isHttpOnly == true,
            expiresDateMs: normalizeCookieExpiresDateMs(cookie.expiresDate),
          ),
        )
        .toList(growable: false);
  }
}

class WebLoginSessionValidator {
  static final Uri _validationUrl = Uri.parse(
    'https://my.hupu.com/pcmapi/pc/space/v1/pm/getPmList',
  );

  final http.Client _client;

  WebLoginSessionValidator({http.Client? client})
    : _client = client ?? http.Client();

  Future<bool> validate(AuthCookieJar cookieJar) async {
    final cookieHeader = _buildCookieHeaderForUri(cookieJar, _validationUrl);
    if (cookieHeader.trim().isEmpty) {
      return false;
    }

    try {
      final response = await _client.post(
        _validationUrl,
        headers: <String, String>{
          ...privateMessageJsonHeaders,
          'user-agent': ApiConfig.userAgent,
          'cookie': cookieHeader,
        },
        body: jsonEncode(<String, Object?>{
          'unreadList': 0,
          'page': <String, int>{'pageNum': 1, 'pageSize': 1},
        }),
      );
      if (response.statusCode != 200) {
        return false;
      }

      final payload = jsonDecode(response.body);
      return payload is Map<String, dynamic> &&
          payload['data'] is Map<String, dynamic>;
    } catch (_) {
      return false;
    }
  }

  void dispose() {
    _client.close();
  }
}

typedef CommunityCookieBootstrapFetcher =
    Future<List<io.Cookie>> Function({
      required Uri uri,
      required Map<String, String> headers,
    });

class BbsCommunityCookieBootstrapService {
  final CommunityCookieBootstrapFetcher _fetchCookies;

  BbsCommunityCookieBootstrapService({
    CommunityCookieBootstrapFetcher? fetchCookies,
  }) : _fetchCookies = fetchCookies ?? _defaultFetchCookies;

  Future<AuthCookieJar> enrich(AuthCookieJar cookieJar) async {
    final cookieHeader = _buildCookieHeaderForUri(
      cookieJar,
      _bbsCommunityBootstrapUri,
    );
    if (cookieHeader.trim().isEmpty) {
      return cookieJar;
    }

    try {
      final responseCookies = await _fetchCookies(
        uri: _bbsCommunityBootstrapUri,
        headers: <String, String>{
          'accept':
              'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
          'cookie': cookieHeader,
          'user-agent': ApiConfig.userAgent,
        },
      );
      if (responseCookies.isEmpty) {
        return cookieJar;
      }

      final mappedCookies = _mapBootstrapCookies(
        responseCookies,
        sourceUri: _bbsCommunityBootstrapUri,
      );
      if (mappedCookies.isEmpty) {
        return cookieJar;
      }

      return AuthCookieJar.fromCookies(<AuthCookieEntry>[
        ...cookieJar.cookies,
        ...mappedCookies,
      ]);
    } catch (_) {
      return cookieJar;
    }
  }

  List<AuthCookieEntry> _mapBootstrapCookies(
    List<io.Cookie> cookies, {
    required Uri sourceUri,
  }) {
    final capturedAt = DateTime.now();
    return cookies
        .map(
          (cookie) => AuthCookieEntry(
            name: cookie.name,
            value: cookie.value.trim(),
            domain: _normalizeBootstrapCookieDomain(cookie, sourceUri),
            path: _normalizeBootstrapCookiePath(cookie.path),
            isSecure: cookie.secure,
            isHttpOnly: cookie.httpOnly,
            expiresDateMs: _resolveBootstrapCookieExpiresDateMs(
              cookie,
              capturedAt,
            ),
          ),
        )
        .where((cookie) => cookie.name.isNotEmpty)
        .toList(growable: false);
  }

  String _normalizeBootstrapCookieDomain(io.Cookie cookie, Uri sourceUri) {
    final rawDomain = cookie.domain?.trim() ?? '';
    if (rawDomain.isEmpty) {
      return sourceUri.host;
    }
    return rawDomain;
  }

  String _normalizeBootstrapCookiePath(String? rawPath) {
    final normalizedPath = rawPath?.trim() ?? '';
    if (normalizedPath.isEmpty) {
      return '/';
    }
    return normalizedPath.startsWith('/') ? normalizedPath : '/$normalizedPath';
  }

  int? _resolveBootstrapCookieExpiresDateMs(
    io.Cookie cookie,
    DateTime capturedAt,
  ) {
    final expires = cookie.expires;
    if (expires != null) {
      return expires.millisecondsSinceEpoch;
    }

    final maxAge = cookie.maxAge;
    if (maxAge == null || maxAge < 0) {
      return null;
    }

    return capturedAt.add(Duration(seconds: maxAge)).millisecondsSinceEpoch;
  }

  static Future<List<io.Cookie>> _defaultFetchCookies({
    required Uri uri,
    required Map<String, String> headers,
  }) async {
    final client = io.HttpClient();
    try {
      final request = await client.getUrl(uri);
      headers.forEach(request.headers.set);
      final response = await request.close();
      await response.drain<void>();
      return response.cookies;
    } finally {
      client.close(force: true);
    }
  }
}
