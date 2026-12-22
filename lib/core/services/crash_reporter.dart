import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../network/trocly_http.dart';

/// Captures uncaught Flutter/platform exceptions locally (rolling 10-entry buffer)
/// and optionally forwards non-blocking crash reports to `POST /health/client-crash`.
class CrashReporterService {
  CrashReporterService._();

  static const String _storageKey = 'trocly_crash_logs_v1';
  static bool enableNetworkReporting = false;

  static Future<void> report(
    Object error,
    StackTrace? stack, {
    String? context,
    bool? sendRemote,
  }) async {
    final msg = error.toString();
    final stackStr = stack?.toString();
    debugPrint('[TroclyCrash] $msg');

    final entry = <String, dynamic>{
      'message': msg.length > 1000 ? msg.substring(0, 1000) : msg,
      if (stackStr != null && stackStr.isNotEmpty)
        'stack':
            stackStr.length > 4000 ? stackStr.substring(0, 4000) : stackStr,
      'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
      if (context != null && context.isNotEmpty) 'route': context,
      'timestamp': DateTime.now().toUtc().toIso8601String(),
    };

    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_storageKey) ?? const [];
      final updated = <String>[jsonEncode(entry), ...raw].take(10).toList();
      await prefs.setStringList(_storageKey, updated);
    } catch (_) {}

    if (sendRemote ?? enableNetworkReporting) {
      unawaited(_postRemote(entry));
    }
  }

  static Future<void> _postRemote(Map<String, dynamic> entry) async {
    try {
      await TroclyHttp.post(
        '/health/client-crash',
        auth: false,
        body: entry,
        timeout: const Duration(seconds: 3),
      );
    } catch (_) {}
  }

  static Future<List<Map<String, dynamic>>> getStoredCrashes() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_storageKey) ?? const [];
      final out = <Map<String, dynamic>>[];
      for (final item in raw) {
        final decoded = jsonDecode(item);
        if (decoded is Map<String, dynamic>) {
          out.add(decoded);
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }
}
