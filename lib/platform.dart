// Native bridge (thoughts/platform). File picking/saving, sharing,
// links, biometric prompt and FLAG_SECURE are implemented in
// MainActivity.kt over the Storage Access Framework and framework
// APIs — no pub plugins, no storage permissions.
import 'dart:typed_data';

import 'package:flutter/services.dart';

class PickedFile {
  PickedFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

class PlatformBridge {
  PlatformBridge._();
  static final PlatformBridge instance = PlatformBridge._();

  static const MethodChannel _channel = MethodChannel('thoughts/platform');

  /// Set by the app: shared text / shortcut arriving while running.
  void Function(String text)? onSharedText;
  void Function()? onNewThoughtShortcut;

  void init() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'sharedText' && call.arguments is String) {
        onSharedText?.call(call.arguments as String);
      } else if (call.method == 'newThought') {
        onNewThoughtShortcut?.call();
      }
      return null;
    });
  }

  // Boot-path calls are in-process and answer instantly on a real
  // device; the timeout only guarantees the splash can never hang
  // forever if the native side fails to reply.
  static const Duration _bootTimeout = Duration(seconds: 2);

  Future<String?> filesDir() async {
    try {
      return await _channel
          .invokeMethod<String>('getFilesDir')
          .timeout(_bootTimeout);
    } catch (_) {
      return null;
    }
  }

  Future<String?> initialSharedText() async {
    try {
      return await _channel
          .invokeMethod<String>('getSharedText')
          .timeout(_bootTimeout);
    } catch (_) {
      return null;
    }
  }

  Future<bool> initialNewThought() async {
    try {
      return await _channel
              .invokeMethod<bool>('getNewThought')
              .timeout(_bootTimeout) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<PickedFile?> pickFile() async {
    final result =
        await _channel.invokeMapMethod<String, Object?>('pickFile');
    if (result == null) return null;
    final bytes = result['bytes'];
    return PickedFile(
      (result['name'] as String?) ?? 'backup.json',
      bytes is Uint8List ? bytes : Uint8List(0),
    );
  }

  /// Returns the saved display name, or null when cancelled.
  Future<String?> saveFile(String name, String mime, Uint8List bytes) async {
    return _channel.invokeMethod<String>('saveFile', <String, Object?>{
      'name': name,
      'mime': mime,
      'bytes': bytes,
    });
  }

  Future<bool> shareText(String text) async {
    try {
      return await _channel.invokeMethod<bool>(
              'shareText', <String, Object?>{'text': text}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openUrl(String url) async {
    try {
      return await _channel.invokeMethod<bool>(
              'openUrl', <String, Object?>{'url': url}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> setSecure(bool enabled) async {
    try {
      await _channel
          .invokeMethod<bool>(
              'setSecure', <String, Object?>{'enabled': enabled})
          .timeout(_bootTimeout);
    } catch (_) {}
  }

  Future<bool> biometricAvailable() async {
    try {
      return await _channel.invokeMethod<bool>('biometricAvailable') ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> biometricAuth() async {
    try {
      return await _channel.invokeMethod<bool>('biometricAuth') ?? false;
    } catch (_) {
      return false;
    }
  }
}
