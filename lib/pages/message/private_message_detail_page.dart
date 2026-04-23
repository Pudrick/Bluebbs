import 'package:bluefish/auth/auth_session_manager.dart';
import 'package:bluefish/services/composer/composer_image_upload_service.dart';
import 'package:bluefish/services/private_message/private_message_detail_service.dart';
import 'package:bluefish/services/private_message/private_message_send_service.dart';
import 'package:bluefish/viewModels/private_message_detail_view_model.dart';
import 'package:bluefish/widgets/private_message/private_message_detail_widget.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:http/http.dart' as http;

class PrivateMessageDetailPage extends StatelessWidget {
  final int puid;
  final String? initialTitle;
  final String? initialAvatarUrl;
  final double bottomInset;

  const PrivateMessageDetailPage({
    super.key,
    required this.puid,
    this.initialTitle,
    this.initialAvatarUrl,
    this.bottomInset = 24,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ChangeNotifierProvider(
          create: (context) => PrivateMessageDetailViewModel(
            puid: puid,
            service: context.read<PrivateMessageDetailService>(),
            sendService: _buildSendService(context),
            imageUploadService: _buildImageUploadService(context),
          )..init(),
          child: PrivateMessageDetailWidget(
            initialTitle: initialTitle,
            initialAvatarUrl: initialAvatarUrl,
            bottomInset: bottomInset,
          ),
        ),
      ),
    );
  }

  PrivateMessageSendService? _buildSendService(BuildContext context) {
    try {
      return PrivateMessageSendService(client: context.read<http.Client>());
    } on ProviderNotFoundException {
      return null;
    }
  }

  ComposerImageUploadService? _buildImageUploadService(BuildContext context) {
    try {
      return HupuComposerImageUploadService(
        authSessionManager: context.read<AuthSessionManager>(),
      );
    } on ProviderNotFoundException {
      return null;
    }
  }
}
