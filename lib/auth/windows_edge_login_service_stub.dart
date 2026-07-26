import 'package:flutter_inappwebview/flutter_inappwebview.dart';

class WindowsEdgeLoginProcess {
  Future<int> get exitCode =>
      Future<int>.error(UnsupportedError('Windows Edge 登录不可用。'));
}

class WindowsEdgeLoginService {
  Future<WindowsEdgeLoginProcess> openLoginWindow(Uri loginUri) =>
      Future<WindowsEdgeLoginProcess>.error(
        UnsupportedError('Windows Edge 登录不可用。'),
      );

  Future<CookieManager> openCookieAccess() =>
      Future<CookieManager>.error(UnsupportedError('Windows Edge 登录不可用。'));

  Future<void> clearCookies() =>
      Future<void>.error(UnsupportedError('Windows Edge 登录不可用。'));

  Future<void> closeCookieAccess() async {}
}
