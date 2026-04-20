import 'dart:io' as io;

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

@immutable
class PickedComposerVideo {
  final String path;
  final String name;
  final int? bytes;
  final Duration? duration;

  const PickedComposerVideo({
    required this.path,
    required this.name,
    this.bytes,
    this.duration,
  });
}

abstract class ComposerVideoPickerService {
  Future<PickedComposerVideo?> pickVideo();
}

class DeviceComposerVideoPickerService implements ComposerVideoPickerService {
  final ImagePicker _picker;

  DeviceComposerVideoPickerService({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  @override
  Future<PickedComposerVideo?> pickVideo() async {
    final pickedFile = await _picker.pickVideo(source: ImageSource.gallery);
    if (pickedFile == null) {
      return null;
    }

    int? bytes;
    try {
      bytes = await pickedFile.length();
    } catch (_) {
      bytes = null;
    }

    final duration = await _probeDuration(pickedFile.path);

    return PickedComposerVideo(
      path: pickedFile.path,
      name: pickedFile.name,
      bytes: bytes,
      duration: duration,
    );
  }

  Future<Duration?> _probeDuration(String path) async {
    final controller = VideoPlayerController.file(io.File(path));
    try {
      await controller.initialize();
      final duration = controller.value.duration;
      if (duration > Duration.zero) {
        return duration;
      }
    } catch (_) {
      return null;
    } finally {
      await controller.dispose();
    }

    return null;
  }
}
