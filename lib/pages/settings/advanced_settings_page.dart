import 'package:bluefish/auth/auth_session_manager.dart';
import 'package:bluefish/auth/auth_session_transfer_service.dart';
import 'package:bluefish/network/api_config.dart';
import 'package:bluefish/models/app_settings.dart';
import 'package:bluefish/models/composer/composer_emotion_catalog.dart';
import 'package:bluefish/services/composer/emotion_config_file_service.dart';
import 'package:bluefish/services/composer/emotion_config_update_service.dart';
import 'package:bluefish/services/thread/reply_page_locator_log_sink.dart';
import 'package:bluefish/viewModels/app_settings_view_model.dart';
import 'package:bluefish/viewModels/composer_emotion_catalog_controller.dart';
import 'package:bluefish/viewModels/current_user_profile_view_model.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

String _formatVideoUploadConfigRefreshIntervalHours(int hours) {
  if (hours % 24 == 0) {
    final days = hours ~/ 24;
    return days == 1 ? '1 天' : '$days 天';
  }
  return '$hours 小时';
}

enum _EmotionConfigFileAction { chooseFile, useBuiltIn }

enum _AuthSessionTransferAction { export, import }

class AdvancedSettingsPage extends StatefulWidget {
  final AuthSessionTransferService? authSessionTransferService;

  const AdvancedSettingsPage({super.key, this.authSessionTransferService});

  @override
  State<AdvancedSettingsPage> createState() => _AdvancedSettingsPageState();
}

class _AdvancedSettingsPageState extends State<AdvancedSettingsPage> {
  late AuthSessionTransferService _authSessionTransferService;
  _AuthSessionTransferAction? _authSessionTransferAction;

  @override
  void initState() {
    super.initState();
    _authSessionTransferService =
        widget.authSessionTransferService ?? AuthSessionTransferService();
  }

  @override
  void didUpdateWidget(covariant AdvancedSettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.authSessionTransferService !=
        widget.authSessionTransferService) {
      _authSessionTransferService =
          widget.authSessionTransferService ?? AuthSessionTransferService();
    }
  }

  Uri? _resolveRemoteEmotionConfigUri() {
    const configuredUrl = 'https://blue-fish.win/api/emotions';
    final normalizedUrl = configuredUrl.trim();
    if (normalizedUrl.isEmpty) {
      return null;
    }

    return Uri.tryParse(normalizedUrl);
  }

  ComposerEmotionCatalogController? _maybeReadEmotionController(
    BuildContext context,
  ) {
    try {
      return context.watch<ComposerEmotionCatalogController>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  CurrentUserProfileViewModel? _maybeReadCurrentUserProfileViewModel(
    BuildContext context,
  ) {
    try {
      return context.read<CurrentUserProfileViewModel>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  void _showMessage(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _exportLoginSession(BuildContext context) async {
    if (_authSessionTransferAction != null) {
      return;
    }

    setState(() {
      _authSessionTransferAction = _AuthSessionTransferAction.export;
    });
    try {
      final result = await _authSessionTransferService.exportSession(
        context.read<AuthSessionManager>(),
      );
      if (result != null && context.mounted) {
        _showMessage(
          context,
          '已导出 ${result.cookieCount} 个 Cookie：${result.path}',
        );
      }
    } on AuthSessionTransferException catch (error) {
      if (context.mounted) {
        _showMessage(context, error.message);
      }
    } finally {
      if (mounted) {
        setState(() {
          _authSessionTransferAction = null;
        });
      }
    }
  }

  Future<void> _importLoginSession(BuildContext context) async {
    if (_authSessionTransferAction != null) {
      return;
    }

    final shouldImport = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('导入登录会话'),
          content: const Text('导入后将覆盖当前登录会话。文件中的 Cookie 会先经过登录校验，校验通过后才会保存。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('选择文件'),
            ),
          ],
        );
      },
    );
    if (shouldImport != true || !context.mounted) {
      return;
    }

    setState(() {
      _authSessionTransferAction = _AuthSessionTransferAction.import;
    });
    try {
      final result = await _authSessionTransferService.importSession(
        context.read<AuthSessionManager>(),
      );
      if (result == null || !context.mounted) {
        return;
      }

      await _maybeReadCurrentUserProfileViewModel(
        context,
      )?.refreshProfile(force: true);
      if (context.mounted) {
        _showMessage(
          context,
          '已从 ${result.fileName} 导入 ${result.cookieCount} 个 Cookie。',
        );
      }
    } on AuthSessionTransferException catch (error) {
      if (context.mounted) {
        _showMessage(context, error.message);
      }
    } finally {
      if (mounted) {
        setState(() {
          _authSessionTransferAction = null;
        });
      }
    }
  }

  Future<void> _clearReplyLocateCacheBeforeDate(
    BuildContext context,
    AppSettingsViewModel settingsViewModel,
  ) async {
    final now = DateTime.now();
    final selectedDate = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(2020),
      lastDate: now,
      helpText: '选择清理截止日期',
    );

    if (selectedDate == null || !context.mounted) {
      return;
    }

    final shouldClear = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('清除指定日期前缓存'),
          content: Text(
            '将清除 ${selectedDate.toLocal().toString().split(' ').first} 之前的回复定位缓存。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('清除'),
            ),
          ],
        );
      },
    );

    if (shouldClear != true || !context.mounted) {
      return;
    }

    final removedCount = await settingsViewModel.clearReplyLocateCacheBefore(
      DateTime(selectedDate.year, selectedDate.month, selectedDate.day),
    );
    if (!context.mounted) {
      return;
    }

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('已清理 $removedCount 条回复定位缓存。')));
  }

  Future<void> _clearAllReplyLocateCache(
    BuildContext context,
    AppSettingsViewModel settingsViewModel,
  ) async {
    final shouldClear = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('清除所有回复定位缓存'),
          content: const Text('该操作会删除所有已保存的回复定位缓存。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('清除全部'),
            ),
          ],
        );
      },
    );

    if (shouldClear != true || !context.mounted) {
      return;
    }

    await settingsViewModel.clearAllReplyLocateCache();
    if (!context.mounted) {
      return;
    }

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('已清除所有回复定位缓存。')));
  }

  Future<void> _openApiVersionOverrideDialog(
    BuildContext context,
    AppSettingsViewModel settingsViewModel,
  ) async {
    final submittedValue = await showDialog<String?>(
      context: context,
      builder: (dialogContext) {
        return _ApiVersionOverrideDialog(
          initialValue: settingsViewModel.settings.apiVersionOverride,
        );
      },
    );

    if (submittedValue == null) {
      return;
    }

    await settingsViewModel.updateApiVersionOverride(submittedValue);
  }

  Future<void> _clearEmotionCache(
    BuildContext context,
    ComposerEmotionCatalogController? emotionController,
  ) async {
    if (emotionController == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('表情缓存服务暂不可用。')));
      return;
    }

    final shouldClear = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('清除表情缓存'),
          content: const Text('将移除已缓存的表情图片，下次打开表情面板时会重新加载。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('清除'),
            ),
          ],
        );
      },
    );

    if (shouldClear != true || !context.mounted) {
      return;
    }

    await emotionController.clearCache();
    if (!context.mounted) {
      return;
    }

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('已清除表情缓存。')));
  }

  Future<void> _openCustomEmotionConfigPicker(
    BuildContext context,
    AppSettingsViewModel settingsViewModel,
    ComposerEmotionCatalogController? emotionController,
  ) async {
    final selectedAction = await showDialog<_EmotionConfigFileAction>(
      context: context,
      builder: (dialogContext) {
        return const _EmotionConfigFileActionDialog();
      },
    );

    if (selectedAction == null) {
      return;
    }

    if (!context.mounted) {
      return;
    }

    final emotionConfigFileService = context.read<EmotionConfigFileService>();
    final currentConfigFilePath =
        settingsViewModel.settings.customEmotionConfigFilePath;
    String? nextConfigFilePath;

    try {
      if (selectedAction == _EmotionConfigFileAction.useBuiltIn) {
        await emotionConfigFileService.clearManagedConfigFile(
          currentConfigFilePath,
        );
        nextConfigFilePath = null;
      } else {
        nextConfigFilePath = await emotionConfigFileService
            .pickCustomConfigFile(currentConfigFilePath: currentConfigFilePath);
        if (nextConfigFilePath == null) {
          return;
        }
      }

      if (emotionController != null) {
        await emotionController.updateCustomConfigFilePath(nextConfigFilePath);
      } else {
        await settingsViewModel.updateCustomEmotionConfigFilePath(
          nextConfigFilePath,
        );
      }
    } on EmotionConfigFileException catch (error) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error.message)));
      return;
    } on ComposerEmotionCatalogException catch (error) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error.message)));
      return;
    }

    if (!context.mounted) {
      return;
    }

    final message = selectedAction == _EmotionConfigFileAction.useBuiltIn
        ? '已恢复内置表情配置。'
        : '已更新表情配置文件。';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _updateEmotionConfigFromRemote(
    BuildContext context,
    AppSettingsViewModel settingsViewModel,
    ComposerEmotionCatalogController? emotionController,
  ) async {
    final currentConfigFilePath = settingsViewModel
        .settings
        .customEmotionConfigFilePath
        ?.trim();
    if (currentConfigFilePath == null || currentConfigFilePath.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('请先设置自定义表情配置文件路径。')));
      return;
    }

    final remoteUri = _resolveRemoteEmotionConfigUri();
    if (remoteUri == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('远程表情配置链接尚未配置。')));
      return;
    }

    final shouldUpdate = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('更新表情配置文件'),
          content: Text('将从远程地址下载最新表情配置 JSON，并覆盖当前配置文件：$currentConfigFilePath'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('更新'),
            ),
          ],
        );
      },
    );

    if (shouldUpdate != true || !context.mounted) {
      return;
    }

    final updateService = EmotionConfigUpdateService(
      client: context.read<http.Client>(),
    );

    try {
      await updateService.updateFromRemote(
        remoteUri: remoteUri,
        currentConfigFilePath: currentConfigFilePath,
      );
      if (emotionController != null) {
        await emotionController.updateCustomConfigFilePath(
          currentConfigFilePath,
        );
      } else {
        await settingsViewModel.updateCustomEmotionConfigFilePath(
          currentConfigFilePath,
        );
      }
    } on EmotionConfigUpdateException catch (error) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error.message)));
      return;
    } on ComposerEmotionCatalogException catch (error) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error.message)));
      return;
    }

    if (!context.mounted) {
      return;
    }

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('已更新表情配置文件。')));
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AppSettingsViewModel>(
      builder: (context, settingsViewModel, _) {
        final settings = settingsViewModel.settings;
        final emotionController = _maybeReadEmotionController(context);
        final emotionConfigSubtitle =
            settings.customEmotionConfigFilePath == null
            ? '当前使用内置配置'
            : '当前自定义配置：${settings.customEmotionConfigFilePath}';

        return Scaffold(
          appBar: AppBar(title: const Text('高级设置')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        color: Theme.of(
                          context,
                        ).colorScheme.onSecondaryContainer,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '通常不需要手动修改这些设置。',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSecondaryContainer,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    ListTile(
                      key: const ValueKey(
                        'advanced-settings-export-login-session',
                      ),
                      leading: const Icon(Icons.file_upload_outlined),
                      title: const Text('导出登录会话'),
                      subtitle: const Text(
                        '保存为明文 JSON。文件内含可直接用于登录的 Cookie，请妥善保管。',
                      ),
                      trailing:
                          _authSessionTransferAction ==
                              _AuthSessionTransferAction.export
                          ? const SizedBox.square(
                              dimension: 24,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.chevron_right_rounded),
                      onTap: _authSessionTransferAction == null
                          ? () => _exportLoginSession(context)
                          : null,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      key: const ValueKey(
                        'advanced-settings-import-login-session',
                      ),
                      leading: const Icon(Icons.file_download_outlined),
                      title: const Text('导入登录会话'),
                      subtitle: const Text('选择此前导出的 JSON；校验通过后覆盖当前登录会话。'),
                      trailing:
                          _authSessionTransferAction ==
                              _AuthSessionTransferAction.import
                          ? const SizedBox.square(
                              dimension: 24,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.chevron_right_rounded),
                      onTap: _authSessionTransferAction == null
                          ? () => _importLoginSession(context)
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  leading: const Icon(Icons.cloud_sync_outlined),
                  title: const Text('API 请求版本号'),
                  subtitle: Text(
                    settings.apiVersionOverride == null
                        ? '当前使用默认 API 版本片段：${ApiConfig.apiVersion}'
                        : '当前自定义 API 版本片段：${settings.apiVersionOverride}',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    _openApiVersionOverrideDialog(context, settingsViewModel);
                  },
                ),
              ),
              const SizedBox(height: 12),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.insert_drive_file_outlined),
                      title: const Text('自定义表情配置文件'),
                      subtitle: Text(
                        emotionController?.errorMessage == null
                            ? emotionConfigSubtitle
                            : '$emotionConfigSubtitle\n${emotionController!.errorMessage!}',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () {
                        _openCustomEmotionConfigPicker(
                          context,
                          settingsViewModel,
                          emotionController,
                        );
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.download_rounded),
                      title: const Text('更新表情配置文件'),
                      subtitle: Text(
                        settings.customEmotionConfigFilePath == null
                            ? '请先设置自定义表情配置文件路径。'
                            : '从远程 URL 下载 JSON，并覆盖当前配置文件。',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () {
                        _updateEmotionConfigFromRemote(
                          context,
                          settingsViewModel,
                          emotionController,
                        );
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.cleaning_services_outlined),
                      title: const Text('清除表情缓存'),
                      subtitle: const Text('删除已缓存的表情图片，后续打开表情面板时会重新下载。'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () {
                        _clearEmotionCache(context, emotionController);
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.schedule_rounded),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '视频上传配置后台刷新周期',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          Text(
                            _formatVideoUploadConfigRefreshIntervalHours(
                              settings.videoUploadConfigRefreshIntervalHours,
                            ),
                            style: Theme.of(context).textTheme.labelLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '用于控制启动后或上传前静默刷新视频上传配置缓存的最短间隔；若上传时收到 481，仍会立即强制刷新一次。',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final hours
                              in AppSettings
                                  .videoUploadConfigRefreshIntervalHoursOptions)
                            ChoiceChip(
                              key: ValueKey(
                                'advanced-settings-video-upload-config-interval-$hours',
                              ),
                              label: Text(
                                _formatVideoUploadConfigRefreshIntervalHours(
                                  hours,
                                ),
                              ),
                              selected:
                                  settings
                                      .videoUploadConfigRefreshIntervalHours ==
                                  hours,
                              onSelected: (_) {
                                settingsViewModel
                                    .updateVideoUploadConfigRefreshIntervalHours(
                                      hours,
                                    );
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '默认值：${_formatVideoUploadConfigRefreshIntervalHours(AppSettings.defaultVideoUploadConfigRefreshIntervalHours)}。',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.tune_rounded),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '回复定位总探测预算',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          Text(
                            '${settings.replyLocateTotalProbeBudget}',
                            style: Theme.of(context).textTheme.labelLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '控制单次跳转前最多探测的帖子页数。',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Slider(
                        value: settings.replyLocateTotalProbeBudget.toDouble(),
                        min: AppSettings.minReplyLocateTotalProbeBudget
                            .toDouble(),
                        max: AppSettings.maxReplyLocateTotalProbeBudget
                            .toDouble(),
                        divisions:
                            AppSettings.maxReplyLocateTotalProbeBudget -
                            AppSettings.minReplyLocateTotalProbeBudget,
                        onChanged: (value) {
                          settingsViewModel.updateReplyLocateTotalProbeBudget(
                            value.round(),
                          );
                        },
                      ),
                      Text(
                        '默认值：${AppSettings.defaultReplyLocateTotalProbeBudget}。',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.linear_scale_rounded),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '回复定位粗探步长',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          Text(
                            '${settings.replyLocateCoarseProbeStride}',
                            style: Theme.of(context).textTheme.labelLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '控制粗探阶段每次探测的页数间隔。',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Slider(
                        value: settings.replyLocateCoarseProbeStride.toDouble(),
                        min: AppSettings.minReplyLocateCoarseProbeStride
                            .toDouble(),
                        max: AppSettings.maxReplyLocateCoarseProbeStride
                            .toDouble(),
                        divisions:
                            ((AppSettings.maxReplyLocateCoarseProbeStride -
                                        AppSettings
                                            .minReplyLocateCoarseProbeStride) /
                                    10)
                                .round(),
                        onChanged: (value) {
                          final rounded = ((value / 10).round() * 10)
                              .clamp(
                                AppSettings.minReplyLocateCoarseProbeStride,
                                AppSettings.maxReplyLocateCoarseProbeStride,
                              )
                              .toInt();
                          settingsViewModel.updateReplyLocateCoarseProbeStride(
                            rounded,
                          );
                        },
                      ),
                      Text(
                        '默认值：${AppSettings.defaultReplyLocateCoarseProbeStride}。',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.storage_rounded),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '回复定位缓存上限',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          Text(
                            '${settings.replyLocateCacheMaxEntries}',
                            style: Theme.of(context).textTheme.labelLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '控制最多保留多少条回复定位缓存记录。',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Slider(
                        value: settings.replyLocateCacheMaxEntries.toDouble(),
                        min: AppSettings.minReplyLocateCacheMaxEntries
                            .toDouble(),
                        max: AppSettings.maxReplyLocateCacheMaxEntries
                            .toDouble(),
                        divisions:
                            ((AppSettings.maxReplyLocateCacheMaxEntries -
                                        AppSettings
                                            .minReplyLocateCacheMaxEntries) /
                                    64)
                                .round(),
                        onChanged: (value) {
                          final rounded = ((value / 64).round() * 64)
                              .clamp(
                                AppSettings.minReplyLocateCacheMaxEntries,
                                AppSettings.maxReplyLocateCacheMaxEntries,
                              )
                              .toInt();
                          settingsViewModel.updateReplyLocateCacheMaxEntries(
                            rounded,
                          );
                        },
                      ),
                      Text(
                        '默认值：${AppSettings.defaultReplyLocateCacheMaxEntries}。',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    SwitchListTile.adaptive(
                      secondary: const Icon(Icons.thumb_up_alt_outlined),
                      title: const Text('自动探测主贴推荐状态'),
                      subtitle: const Text('开启后帖子页会切换到自动探测模式。'),
                      value: settings.autoProbeThreadRecommendStatus,
                      onChanged: (value) {
                        settingsViewModel.updateAutoProbeThreadRecommendStatus(
                          value,
                        );
                      },
                    ),
                    const Divider(height: 1),
                    SwitchListTile.adaptive(
                      secondary: const Icon(Icons.receipt_long_rounded),
                      title: const Text('生成跳转日志'),
                      subtitle: const Text('记录回复跳转到详情页时的定位计算过程。'),
                      value: settings.generateJumpLogs,
                      onChanged: (value) {
                        settingsViewModel.updateGenerateJumpLogs(value);
                      },
                    ),
                    if (settings.generateJumpLogs) ...[
                      const Divider(height: 1),
                      const _JumpLogDirectoryTile(),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.cleaning_services_rounded),
                      title: const Text('清除指定日期前的回复定位缓存'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () {
                        _clearReplyLocateCacheBeforeDate(
                          context,
                          settingsViewModel,
                        );
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.delete_sweep_rounded),
                      title: const Text('清除所有回复定位缓存'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () {
                        _clearAllReplyLocateCache(context, settingsViewModel);
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _JumpLogDirectoryTile extends StatefulWidget {
  const _JumpLogDirectoryTile();

  @override
  State<_JumpLogDirectoryTile> createState() => _JumpLogDirectoryTileState();
}

class _JumpLogDirectoryTileState extends State<_JumpLogDirectoryTile> {
  late final Future<String> _directoryPathFuture;

  @override
  void initState() {
    super.initState();
    _directoryPathFuture = ReplyPageLocatorLogSink().resolveLogDirectoryPath();
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.folder_open_rounded),
      title: const Text('跳转日志保存目录'),
      subtitle: FutureBuilder<String>(
        future: _directoryPathFuture,
        builder: (context, snapshot) {
          final subtitle = switch (snapshot.connectionState) {
            ConnectionState.done when snapshot.hasData => snapshot.data!,
            ConnectionState.done => '无法确定保存目录',
            _ => '正在解析保存目录...',
          };
          return Text(subtitle);
        },
      ),
    );
  }
}

class _ApiVersionOverrideDialog extends StatefulWidget {
  final String? initialValue;

  const _ApiVersionOverrideDialog({this.initialValue});

  @override
  State<_ApiVersionOverrideDialog> createState() =>
      _ApiVersionOverrideDialogState();
}

class _ApiVersionOverrideDialogState extends State<_ApiVersionOverrideDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue ?? '');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('API 请求版本号'),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '请输入 API URL 中的 APP 版本号片段。',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _controller,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'API 请求版本号',
                  hintText: ApiConfig.defaultApiVersion,
                  helperText: '留空会恢复默认值',
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _EmotionConfigFileActionDialog extends StatelessWidget {
  const _EmotionConfigFileActionDialog();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('自定义表情配置文件'),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '请选择一个本地 JSON 文件。如需停用自定义配置，也可以直接恢复到内置表情配置。',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () =>
              Navigator.of(context).pop(_EmotionConfigFileAction.useBuiltIn),
          child: const Text('使用内置配置'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop(_EmotionConfigFileAction.chooseFile),
          child: const Text('选择文件'),
        ),
      ],
    );
  }
}
