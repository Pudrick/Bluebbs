import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart'
    show ChannelController, InternalChannelController;
import 'package:path_provider/path_provider.dart';

class WindowsEdgeLoginProcess {
  final Process _process;

  WindowsEdgeLoginProcess(this._process);

  Future<int> get exitCode => _process.exitCode;
}

class WindowsEdgeLoginService {
  static const String _profileDirectoryName = 'windows_edge_login_profile';

  WebViewEnvironment? _webViewEnvironment;
  CookieManager? _cookieManager;
  Directory? _profileRoot;

  Future<WindowsEdgeLoginProcess> openLoginWindow(Uri loginUri) async {
    await closeCookieAccess();

    final profileRoot = await _getProfileRoot();
    final edgeUserDataDirectory = Directory(
      '${profileRoot.path}${Platform.pathSeparator}EBWebView',
    );
    await edgeUserDataDirectory.create(recursive: true);

    final edgeExecutable = await _findEdgeExecutable();
    final process = await Process.start(edgeExecutable.path, <String>[
      '--user-data-dir=${edgeUserDataDirectory.path}',
      '--no-first-run',
      '--no-default-browser-check',
      '--app=$loginUri',
    ]);
    unawaited(process.stdout.drain<void>());
    unawaited(process.stderr.drain<void>());
    return WindowsEdgeLoginProcess(process);
  }

  Future<CookieManager> openCookieAccess() async {
    final existingCookieManager = _cookieManager;
    if (existingCookieManager != null) {
      return existingCookieManager;
    }

    final profileRoot = await _getProfileRoot();
    Object? lastError;
    for (var attempt = 0; attempt < 5; attempt += 1) {
      try {
        final environment = await WebViewEnvironment.create(
          settings: WebViewEnvironmentSettings(
            userDataFolder: profileRoot.path,
          ),
        );
        _webViewEnvironment = environment;
        final cookieManager = CookieManager.instance(
          webViewEnvironment: environment,
        );
        _cookieManager = cookieManager;
        return cookieManager;
      } catch (error) {
        lastError = error;
        await closeCookieAccess();
        if (attempt < 4) {
          await Future<void>.delayed(const Duration(milliseconds: 350));
        }
      }
    }

    throw StateError('无法读取 Edge 登录状态：$lastError');
  }

  Future<void> clearCookies() async {
    try {
      final cookieManager = await openCookieAccess();
      await cookieManager.deleteAllCookies();
    } finally {
      await closeCookieAccess();
    }
  }

  Future<void> closeCookieAccess() async {
    _cookieManager = null;
    final environment = _webViewEnvironment;
    _webViewEnvironment = null;
    if (environment != null) {
      // flutter_inappwebview_windows 0.6.0 binds created environments to the
      // static environment ID. Rebind the channel before disposing it.
      final channelController = environment.platform as ChannelController;
      channelController.disposeChannel();
      channelController.channel = MethodChannel(
        'com.pichillilorenzo/flutter_webview_environment_${environment.id}',
      );
      await environment.dispose();
    }
  }

  Future<Directory> _getProfileRoot() async {
    final existingProfileRoot = _profileRoot;
    if (existingProfileRoot != null) {
      return existingProfileRoot;
    }

    final supportDirectory = await getApplicationSupportDirectory();
    final profileRoot = Directory(
      '${supportDirectory.path}${Platform.pathSeparator}'
      '$_profileDirectoryName',
    );
    await profileRoot.create(recursive: true);
    _profileRoot = profileRoot;
    return profileRoot;
  }

  Future<File> _findEdgeExecutable() async {
    final environment = Platform.environment;
    final baseDirectories = <String?>[
      environment['PROGRAMFILES(X86)'],
      environment['PROGRAMFILES'],
      environment['LOCALAPPDATA'],
    ];

    for (final baseDirectory in baseDirectories) {
      if (baseDirectory == null || baseDirectory.trim().isEmpty) {
        continue;
      }
      final candidate = File(
        '$baseDirectory${Platform.pathSeparator}Microsoft'
        '${Platform.pathSeparator}Edge${Platform.pathSeparator}Application'
        '${Platform.pathSeparator}msedge.exe',
      );
      if (await candidate.exists()) {
        return candidate;
      }
    }

    final whereResult = await Process.run('where.exe', <String>['msedge.exe']);
    if (whereResult.exitCode == 0) {
      final paths = '${whereResult.stdout}'
          .split(RegExp(r'[\r\n]+'))
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .toList(growable: false);
      if (paths.isNotEmpty) {
        final firstPath = paths.first;
        final candidate = File(firstPath);
        if (await candidate.exists()) {
          return candidate;
        }
      }
    }

    throw StateError('未找到 Microsoft Edge，请先安装或修复 Edge。');
  }
}
