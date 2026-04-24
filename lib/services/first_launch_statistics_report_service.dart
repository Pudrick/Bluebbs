import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef FirstLaunchStatisticsConsentRequester = Future<bool?> Function();

class FirstLaunchStatisticsReportService {
  static final Uri _reportUri = Uri.parse(
    'https://blue-fish.win/api/statistics/first-launch',
  );
  static const String _reportDecisionRecordedKey =
      'app.first_launch_statistics_report_decision_recorded';
  static const String _reportSentKey =
      'app.first_launch_statistics_report_sent';

  final http.Client? _client;
  final Future<SharedPreferences> Function() _preferencesLoader;
  final Future<PackageInfo> Function() _packageInfoLoader;

  FirstLaunchStatisticsReportService({
    http.Client? client,
    Future<SharedPreferences> Function()? preferencesLoader,
    Future<PackageInfo> Function()? packageInfoLoader,
  }) : _client = client,
       _preferencesLoader = preferencesLoader ?? SharedPreferences.getInstance,
       _packageInfoLoader = packageInfoLoader ?? PackageInfo.fromPlatform;

  Future<void> requestConsentAndReportCurrentVersionIfNeeded({
    required FirstLaunchStatisticsConsentRequester requestConsent,
  }) async {
    try {
      final prefs = await _preferencesLoader();
      if (_hasRecordedDecision(prefs)) {
        return;
      }

      final consentGranted = await requestConsent();
      if (consentGranted == null) {
        return;
      }

      await prefs.setBool(_reportDecisionRecordedKey, true);
      if (!consentGranted) {
        return;
      }

      await prefs.setBool(_reportSentKey, true);

      final packageInfo = await _packageInfoLoader();
      final version = _composeReportedVersion(packageInfo);
      if (version.isEmpty) {
        return;
      }

      await _sendVersionReport(version);
    } catch (_) {
      // Best-effort startup report: failures must not block app launch.
    }
  }

  Future<void> _sendVersionReport(String version) async {
    final client = _client ?? http.Client();
    try {
      await client.post(
        _reportUri,
        headers: const <String, String>{
          'content-type': 'text/plain; charset=UTF-8',
        },
        body: version,
      );
    } finally {
      if (_client == null) {
        client.close();
      }
    }
  }

  static String _composeReportedVersion(PackageInfo packageInfo) {
    final version = packageInfo.version.trim();
    final buildNumber = packageInfo.buildNumber.trim();
    if (version.isEmpty) {
      return buildNumber;
    }
    if (buildNumber.isEmpty) {
      return version;
    }
    return '$version+$buildNumber';
  }

  static bool _hasRecordedDecision(SharedPreferences prefs) {
    return (prefs.getBool(_reportDecisionRecordedKey) ?? false) ||
        (prefs.getBool(_reportSentKey) ?? false);
  }
}
