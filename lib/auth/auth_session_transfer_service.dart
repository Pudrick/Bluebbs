import 'dart:convert';
import 'dart:typed_data';

import 'package:bluefish/auth/auth_cookie_jar.dart';
import 'package:bluefish/auth/auth_session_manager.dart';
import 'package:bluefish/auth/web_login_session_service.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException;

class AuthSessionTransferException implements Exception {
  final String message;

  const AuthSessionTransferException(this.message);

  @override
  String toString() => message;
}

class AuthSessionExportResult {
  final String path;
  final int cookieCount;

  const AuthSessionExportResult({
    required this.path,
    required this.cookieCount,
  });
}

class AuthSessionImportResult {
  final String fileName;
  final int cookieCount;

  const AuthSessionImportResult({
    required this.fileName,
    required this.cookieCount,
  });
}

typedef AuthSessionSaveLocationPicker =
    Future<String?> Function({required String suggestedName});
typedef AuthSessionImportFilePicker = Future<XFile?> Function();
typedef AuthSessionFileWriter =
    Future<void> Function({
      required String path,
      required String fileName,
      required Uint8List bytes,
    });
typedef AuthSessionValidator = Future<bool> Function(AuthCookieJar cookieJar);

class AuthSessionTransferService {
  static const String fileFormat = 'bluefish-auth-session';
  static const int schemaVersion = 1;
  static const int maximumImportFileSizeBytes = 1024 * 1024;

  final AuthSessionSaveLocationPicker _saveLocationPicker;
  final AuthSessionImportFilePicker _importFilePicker;
  final AuthSessionFileWriter _fileWriter;
  final AuthSessionValidator _sessionValidator;
  final DateTime Function() _clock;

  AuthSessionTransferService({
    AuthSessionSaveLocationPicker? saveLocationPicker,
    AuthSessionImportFilePicker? importFilePicker,
    AuthSessionFileWriter? fileWriter,
    AuthSessionValidator? sessionValidator,
    DateTime Function()? clock,
  }) : _saveLocationPicker = saveLocationPicker ?? _defaultSaveLocationPicker,
       _importFilePicker = importFilePicker ?? _defaultImportFilePicker,
       _fileWriter = fileWriter ?? _defaultFileWriter,
       _sessionValidator = sessionValidator ?? _defaultSessionValidator,
       _clock = clock ?? DateTime.now;

  Future<AuthSessionExportResult?> exportSession(
    AuthSessionManager sessionManager,
  ) async {
    final now = _clock();
    final cookieJar = AuthCookieJar.fromCookies(
      sessionManager.loginCookieEntries.where(
        (cookie) => !cookie.isExpiredAt(now),
      ),
    );
    if (cookieJar.isEmpty) {
      throw const AuthSessionTransferException('当前没有可导出的网页登录会话。');
    }

    final fileName = _buildSuggestedFileName(now);
    try {
      final path = await _saveLocationPicker(suggestedName: fileName);
      if (path == null) {
        return null;
      }

      final payload = encodeSessionFile(cookieJar.cookies, exportedAt: now);
      await _fileWriter(
        path: path,
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(payload)),
      );
      return AuthSessionExportResult(
        path: path,
        cookieCount: cookieJar.cookies.length,
      );
    } on AuthSessionTransferException {
      rethrow;
    } on MissingPluginException {
      throw const AuthSessionTransferException('当前平台暂不支持导出登录会话。');
    } on PlatformException catch (error) {
      throw AuthSessionTransferException(error.message ?? '导出登录会话失败。');
    } on Exception {
      throw const AuthSessionTransferException('导出登录会话失败。');
    }
  }

  Future<AuthSessionImportResult?> importSession(
    AuthSessionManager sessionManager,
  ) async {
    try {
      final selectedFile = await _importFilePicker();
      if (selectedFile == null) {
        return null;
      }

      final fileLength = await selectedFile.length();
      if (fileLength > maximumImportFileSizeBytes) {
        throw const AuthSessionTransferException('登录会话文件过大，无法导入。');
      }

      final bytes = await selectedFile.readAsBytes();
      if (bytes.length > maximumImportFileSizeBytes) {
        throw const AuthSessionTransferException('登录会话文件过大，无法导入。');
      }

      final cookieJar = decodeSessionFile(utf8.decode(bytes));
      final isValid = await _sessionValidator(cookieJar);
      if (!isValid) {
        throw const AuthSessionTransferException('登录会话校验未通过，请检查网络或确认会话仍然有效。');
      }

      await sessionManager.saveLoginCookieEntries(cookieJar.cookies);
      if (sessionManager.canUseDebugOverride) {
        await sessionManager.clearDebugOverrideCookies();
      }
      final selectedFileName = selectedFile.name.trim();
      return AuthSessionImportResult(
        fileName: selectedFileName.isEmpty ? '登录会话文件' : selectedFileName,
        cookieCount: cookieJar.cookies.length,
      );
    } on AuthSessionTransferException {
      rethrow;
    } on FormatException {
      throw const AuthSessionTransferException('登录会话文件不是有效的 UTF-8 JSON。');
    } on MissingPluginException {
      throw const AuthSessionTransferException('当前平台暂不支持导入登录会话。');
    } on PlatformException catch (error) {
      throw AuthSessionTransferException(error.message ?? '导入登录会话失败。');
    } on Exception {
      throw const AuthSessionTransferException('读取或导入登录会话文件失败。');
    }
  }

  static String encodeSessionFile(
    Iterable<AuthCookieEntry> cookies, {
    required DateTime exportedAt,
  }) {
    final cookieJar = AuthCookieJar.fromCookies(cookies);
    final document = <String, Object?>{
      'format': fileFormat,
      'schemaVersion': schemaVersion,
      'exportedAt': exportedAt.toUtc().toIso8601String(),
      'cookies': cookieJar.cookies
          .map((cookie) => cookie.toJson())
          .toList(growable: false),
    };
    return '${const JsonEncoder.withIndent('  ').convert(document)}\n';
  }

  static AuthCookieJar decodeSessionFile(String rawValue) {
    Object? decoded;
    try {
      decoded = jsonDecode(rawValue);
    } on FormatException {
      throw const AuthSessionTransferException('登录会话文件不是有效的 JSON。');
    }

    if (decoded is! Map<String, dynamic> ||
        decoded['format'] != fileFormat ||
        decoded['schemaVersion'] != schemaVersion) {
      throw const AuthSessionTransferException('不支持的登录会话文件格式或版本。');
    }

    final rawCookies = decoded['cookies'];
    if (rawCookies is! List || rawCookies.isEmpty) {
      throw const AuthSessionTransferException('登录会话文件中没有 Cookie。');
    }

    final cookies = <AuthCookieEntry>[];
    for (final rawCookie in rawCookies) {
      if (rawCookie is! Map<String, dynamic> ||
          !_hasValidCookieFieldTypes(rawCookie)) {
        throw const AuthSessionTransferException('登录会话文件包含无效的 Cookie。');
      }
      final cookie = AuthCookieEntry.fromJson(rawCookie);
      if (cookie == null) {
        throw const AuthSessionTransferException('登录会话文件包含无效的 Cookie。');
      }
      cookies.add(cookie);
    }

    final cookieJar = AuthCookieJar.fromCookies(cookies);
    if (cookieJar.isEmpty) {
      throw const AuthSessionTransferException('登录会话文件中没有有效 Cookie。');
    }
    return cookieJar;
  }

  static bool _hasValidCookieFieldTypes(Map<String, dynamic> cookie) {
    return cookie['name'] is String &&
        cookie['value'] is String &&
        (cookie['domain'] == null || cookie['domain'] is String) &&
        cookie['path'] is String &&
        cookie['isSecure'] is bool &&
        cookie['isHttpOnly'] is bool &&
        (cookie['expiresDateMs'] == null || cookie['expiresDateMs'] is num);
  }

  static String _buildSuggestedFileName(DateTime instant) {
    final local = instant.toLocal();
    String twoDigits(int value) => value.toString().padLeft(2, '0');
    return 'bluefish-login-session-'
        '${local.year}${twoDigits(local.month)}${twoDigits(local.day)}-'
        '${twoDigits(local.hour)}${twoDigits(local.minute)}${twoDigits(local.second)}.json';
  }

  static Future<String?> _defaultSaveLocationPicker({
    required String suggestedName,
  }) async {
    final location = await getSaveLocation(
      acceptedTypeGroups: const <XTypeGroup>[
        XTypeGroup(label: 'JSON', extensions: <String>['json']),
      ],
      suggestedName: suggestedName,
      confirmButtonText: '导出',
    );
    return location?.path;
  }

  static Future<XFile?> _defaultImportFilePicker() {
    return openFile(
      acceptedTypeGroups: const <XTypeGroup>[
        XTypeGroup(label: 'JSON', extensions: <String>['json']),
      ],
      confirmButtonText: '导入',
    );
  }

  static Future<void> _defaultFileWriter({
    required String path,
    required String fileName,
    required Uint8List bytes,
  }) {
    return XFile.fromData(
      bytes,
      mimeType: 'application/json',
      name: fileName,
    ).saveTo(path);
  }

  static Future<bool> _defaultSessionValidator(AuthCookieJar cookieJar) async {
    final validator = WebLoginSessionValidator();
    try {
      return await validator.validate(cookieJar);
    } finally {
      validator.dispose();
    }
  }
}
