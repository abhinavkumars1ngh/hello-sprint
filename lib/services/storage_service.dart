import 'dart:convert';
import 'dart:io';

import '../models/game_models.dart';

/// Ultra-lightweight, zero-dependency persistence (<1 KB total, zero cache).
class StorageService {
  StorageService({String? overridePath}) : _overridePath = overridePath;

  final String? _overridePath;
  static const String _fileName = 'cinnarun_save_v1.json';

  File? _resolveFile() {
    if (_overridePath != null) {
      return File(_overridePath);
    }
    try {
      // On iOS, systemTemp is <AppContainer>/tmp; parent/Documents is the
      // persistent sandbox Documents directory (no CocoaPods/path_provider needed).
      final containerDir = Directory.systemTemp.parent;
      final docsDir = Directory('${containerDir.path}/Documents');
      if (docsDir.existsSync()) {
        return File('${docsDir.path}/$_fileName');
      }
      return File('${Directory.systemTemp.path}/$_fileName');
    } catch (_) {
      return null;
    }
  }

  Future<SaveData> load() async {
    try {
      final file = _resolveFile();
      if (file == null || !await file.exists()) {
        return SaveData();
      }
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return SaveData();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return SaveData.fromJson(decoded);
      }
    } catch (_) {
      // Gracefully fall back to defaults if storage is unavailable.
    }
    return SaveData();
  }

  Future<void> save(SaveData data) async {
    try {
      final file = _resolveFile();
      if (file == null) return;
      await file.writeAsString(jsonEncode(data.toJson()), flush: true);
    } catch (_) {
      // Never crash gameplay on a storage write error.
    }
  }
}
