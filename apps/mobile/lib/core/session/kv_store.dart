import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 敏感会话存储抽象（便于单元测试与跨平台安全降级）。
abstract class SecureKvStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// 基于系统安全存储的实现；若桌面未签名环境钥匙串不可用则自动降级为内存存储。
class PlatformSecureKvStore implements SecureKvStore {
  PlatformSecureKvStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  final Map<String, String> _memoryFallback = <String, String>{};
  bool _fallbackActive = false;

  bool get isUsingMemoryFallback => _fallbackActive;

  @override
  Future<String?> read(String key) async {
    if (_fallbackActive) return _memoryFallback[key];
    try {
      return await _storage.read(key: key);
    } catch (_) {
      _fallbackActive = true;
      return _memoryFallback[key];
    }
  }

  @override
  Future<void> write(String key, String value) async {
    if (_fallbackActive) {
      _memoryFallback[key] = value;
      return;
    }
    try {
      await _storage.write(key: key, value: value);
    } catch (_) {
      _fallbackActive = true;
      _memoryFallback[key] = value;
    }
  }

  @override
  Future<void> delete(String key) async {
    _memoryFallback.remove(key);
    if (_fallbackActive) return;
    try {
      await _storage.delete(key: key);
    } catch (_) {
      _fallbackActive = true;
    }
  }
}

/// 纯内存安全存储实现（用于测试）。
class MemorySecureKvStore implements SecureKvStore {
  final Map<String, String> _data = <String, String>{};

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async {
    _data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _data.remove(key);
  }
}

/// 普通非敏感偏好存储抽象（保存服务地址、主题模式、待确认交易元数据）。
abstract class PrefsStore {
  String? getString(String key);
  Future<void> setString(String key, String value);
  Future<void> remove(String key);
}

class SharedPrefsStore implements PrefsStore {
  SharedPrefsStore(this._prefs);

  final SharedPreferences _prefs;

  @override
  String? getString(String key) => _prefs.getString(key);

  @override
  Future<void> setString(String key, String value) async {
    await _prefs.setString(key, value);
  }

  @override
  Future<void> remove(String key) async {
    await _prefs.remove(key);
  }
}

class MemoryPrefsStore implements PrefsStore {
  final Map<String, String> _data = <String, String>{};

  @override
  String? getString(String key) => _data[key];

  @override
  Future<void> setString(String key, String value) async {
    _data[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    _data.remove(key);
  }
}
