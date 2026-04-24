import 'dart:async';

import 'package:bluefish/app/app_provider_scope.dart';
import 'package:bluefish/app/app_services.dart';
import 'package:bluefish/app/app_session.dart';
import 'package:bluefish/router/app_router.dart';
import 'package:bluefish/services/first_launch_statistics_report_service.dart';
import 'package:bluefish/services/thread/reply_page_locator_cache_service.dart';
import 'package:bluefish/userdata/theme_settings.dart';
import 'package:bluefish/viewModels/app_settings_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

Future<void> main() async => launchApp();

Future<void> launchApp({
  FirstLaunchStatisticsReportService? firstLaunchStatisticsReportService,
  GlobalKey<NavigatorState>? rootNavigatorKey,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  final resolvedFirstLaunchStatisticsReportService =
      firstLaunchStatisticsReportService ??
      FirstLaunchStatisticsReportService();
  final resolvedRootNavigatorKey =
      rootNavigatorKey ??
      GlobalKey<NavigatorState>(debugLabel: 'rootNavigator');

  final appSession = await AppSession.bootstrap();
  final replyPageLocatorCacheService = ReplyPageLocatorCacheService();
  await replyPageLocatorCacheService.ensureInitialized();
  final settingsViewModel = await AppSettingsViewModel.create(
    replyPageLocatorCacheService: replyPageLocatorCacheService,
  );
  final appServices = await AppServices.bootstrap(
    httpClient: appSession.httpClient,
    settingsViewModel: settingsViewModel,
    replyPageLocatorCacheService: replyPageLocatorCacheService,
  );
  final router = buildAppRouter(rootNavigatorKey: resolvedRootNavigatorKey);

  runApp(
    BluefishApp(
      appSession: appSession,
      appServices: appServices,
      settingsViewModel: settingsViewModel,
      router: router,
      firstLaunchStatisticsReportService:
          resolvedFirstLaunchStatisticsReportService,
      rootNavigatorKey: resolvedRootNavigatorKey,
    ),
  );
}

class BluefishApp extends StatelessWidget {
  final AppSession appSession;
  final AppServices appServices;
  final AppSettingsViewModel settingsViewModel;
  final GoRouter router;
  final FirstLaunchStatisticsReportService firstLaunchStatisticsReportService;
  final GlobalKey<NavigatorState> rootNavigatorKey;

  const BluefishApp({
    super.key,
    required this.appSession,
    required this.appServices,
    required this.settingsViewModel,
    required this.router,
    required this.firstLaunchStatisticsReportService,
    required this.rootNavigatorKey,
  });

  @override
  Widget build(BuildContext context) {
    return _FirstLaunchStatisticsConsentCoordinator(
      reportService: firstLaunchStatisticsReportService,
      rootNavigatorKey: rootNavigatorKey,
      child: AppProviderScope(
        appSession: appSession,
        appServices: appServices,
        settingsViewModel: settingsViewModel,
        child: Consumer<AppSettingsViewModel>(
          builder: (context, appSettings, _) {
            return MaterialApp.router(
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
                FlutterQuillLocalizations.delegate,
              ],
              supportedLocales: const [Locale('zh'), Locale('en')],
              routerConfig: router,
              theme: buildAppTheme(
                appSettings.settings,
                brightness: Brightness.light,
              ),
              darkTheme: buildAppTheme(
                appSettings.settings,
                brightness: Brightness.dark,
              ),
              themeMode: appSettings.settings.themeMode,
            );
          },
        ),
      ),
    );
  }
}

class _FirstLaunchStatisticsConsentCoordinator extends StatefulWidget {
  final FirstLaunchStatisticsReportService reportService;
  final GlobalKey<NavigatorState> rootNavigatorKey;
  final Widget child;

  const _FirstLaunchStatisticsConsentCoordinator({
    required this.reportService,
    required this.rootNavigatorKey,
    required this.child,
  });

  @override
  State<_FirstLaunchStatisticsConsentCoordinator> createState() =>
      _FirstLaunchStatisticsConsentCoordinatorState();
}

class _FirstLaunchStatisticsConsentCoordinatorState
    extends State<_FirstLaunchStatisticsConsentCoordinator> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }

      unawaited(
        widget.reportService.requestConsentAndReportCurrentVersionIfNeeded(
          requestConsent: _requestConsent,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;

  Future<bool?> _requestConsent() async {
    final navigatorContext = widget.rootNavigatorKey.currentContext;
    if (!mounted || navigatorContext == null) {
      return null;
    }

    final consentGranted = await showDialog<bool>(
      context: navigatorContext,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('安装量统计'),
          content: const Text('发送当前该应用版本信息，以统计安装量？（该信息出现一次，后续不再出现）'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('拒绝'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('同意'),
            ),
          ],
        );
      },
    );
    return consentGranted ?? false;
  }
}
