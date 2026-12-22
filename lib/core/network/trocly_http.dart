import 'dart:convert';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart' show MediaType;
import '../constants/api_constants.dart';
import '../i18n/app_translations.dart';
import '../../controllers/auth_controller.dart';

/// Centralized HTTP client for Trocly Mobile:
/// - Shared keep-alive `http.Client`
/// - Strict timeout (default 20s, no infinite spinners)
/// - Automatic `Authorization: Bearer` header injection
/// - Automatic single-retry `401 -> refreshAccessToken() -> retry`
/// - Multipart upload support with the same refresh-retry behaviour
/// - Centralized extraction of NestJS error messages (string OR validation
///   array, with Arabic `messageAr` honoured when the UI is in Arabic)
class TroclyHttp {
  TroclyHttp._();

  static final http.Client _client = http.Client();
  static const Duration defaultTimeout = Duration(seconds: 20);
  static Future<bool>? _inFlightRefresh;

  static Uri _resolve(String pathOrUrl, Map<String, String>? queryParameters) {
    final Uri uri;
    if (pathOrUrl.startsWith('http://') || pathOrUrl.startsWith('https://')) {
      uri = Uri.parse(pathOrUrl);
    } else {
      final normalized = pathOrUrl.startsWith('/') ? pathOrUrl : '/$pathOrUrl';
      uri = Uri.parse('${ApiConstants.baseUrl}$normalized');
    }
    if (queryParameters == null || queryParameters.isEmpty) return uri;
    return uri.replace(
      queryParameters: <String, String>{
        ...uri.queryParameters,
        ...queryParameters,
      },
    );
  }

  static Map<String, String> _buildHeaders({
    bool auth = true,
    Map<String, String>? extra,
    bool jsonContentType = true,
  }) {
    final headers = <String, String>{
      if (jsonContentType) 'Content-Type': 'application/json',
      ...?extra,
    };
    if (auth && Get.isRegistered<AuthController>()) {
      final token = Get.find<AuthController>().authToken.value;
      if (token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    return headers;
  }

  static Future<bool> _tryRefreshOnce() async {
    if (!Get.isRegistered<AuthController>()) return false;
    final auth = Get.find<AuthController>();
    if (auth.refreshToken.value.isEmpty) return false;
    _inFlightRefresh ??= auth.refreshAccessToken().whenComplete(() {
      _inFlightRefresh = null;
    });
    return _inFlightRefresh!;
  }

  static Future<http.Response> _sendWithRefresh(
    Future<http.Response> Function(Map<String, String> headers) runner, {
    bool auth = true,
    Map<String, String>? headers,
    Duration? timeout,
    bool jsonContentType = true,
  }) async {
    final t = timeout ?? defaultTimeout;
    Map<String, String> build() =>
        _buildHeaders(auth: auth, extra: headers, jsonContentType: jsonContentType);
    var res = await runner(build()).timeout(t);
    if (res.statusCode == 401 && auth) {
      final refreshed = await _tryRefreshOnce();
      if (refreshed) {
        res = await runner(build()).timeout(t);
      }
    }
    return res;
  }

  static Future<http.Response> get(
    String pathOrUrl, {
    bool auth = true,
    Map<String, String>? headers,
    Map<String, String>? queryParameters,
    Duration? timeout,
  }) {
    final uri = _resolve(pathOrUrl, queryParameters);
    return _sendWithRefresh(
      (h) => _client.get(uri, headers: h),
      auth: auth,
      headers: headers,
      timeout: timeout,
    );
  }

  static Future<http.Response> post(
    String pathOrUrl, {
    Object? body,
    bool auth = true,
    Map<String, String>? headers,
    Map<String, String>? queryParameters,
    Duration? timeout,
  }) {
    final uri = _resolve(pathOrUrl, queryParameters);
    final encoded = body == null || body is String ? body : jsonEncode(body);
    return _sendWithRefresh(
      (h) => _client.post(uri, headers: h, body: encoded),
      auth: auth,
      headers: headers,
      timeout: timeout,
    );
  }

  static Future<http.Response> patch(
    String pathOrUrl, {
    Object? body,
    bool auth = true,
    Map<String, String>? headers,
    Map<String, String>? queryParameters,
    Duration? timeout,
  }) {
    final uri = _resolve(pathOrUrl, queryParameters);
    final encoded = body == null || body is String ? body : jsonEncode(body);
    return _sendWithRefresh(
      (h) => _client.patch(uri, headers: h, body: encoded),
      auth: auth,
      headers: headers,
      timeout: timeout,
    );
  }

  static Future<http.Response> put(
    String pathOrUrl, {
    Object? body,
    bool auth = true,
    Map<String, String>? headers,
    Map<String, String>? queryParameters,
    Duration? timeout,
  }) {
    final uri = _resolve(pathOrUrl, queryParameters);
    final encoded = body == null || body is String ? body : jsonEncode(body);
    return _sendWithRefresh(
      (h) => _client.put(uri, headers: h, body: encoded),
      auth: auth,
      headers: headers,
      timeout: timeout,
    );
  }

  static Future<http.Response> delete(
    String pathOrUrl, {
    bool auth = true,
    Map<String, String>? headers,
    Map<String, String>? queryParameters,
    Duration? timeout,
  }) {
    final uri = _resolve(pathOrUrl, queryParameters);
    return _sendWithRefresh(
      (h) => _client.delete(uri, headers: h),
      auth: auth,
      headers: headers,
      timeout: timeout,
    );
  }

  /// Uploads bytes as `multipart/form-data` (single file field).
  /// The request is rebuilt on a 401 retry so the file bytes can be resent
  /// after a silent access-token refresh, matching JSON-call behaviour.
  static Future<http.Response> postMultipart(
    String pathOrUrl, {
    required List<int> bytes,
    required String filename,
    String field = 'file',
    MediaType? contentType,
    bool auth = true,
    Map<String, String>? headers,
    Map<String, String>? queryParameters,
    Duration? timeout,
  }) {
    final uri = _resolve(pathOrUrl, queryParameters);
    return _sendWithRefresh(
      (h) async {
        final request = http.MultipartRequest('POST', uri);
        request.headers.addAll(h);
        request.files.add(
          http.MultipartFile.fromBytes(
            field,
            bytes,
            filename: filename,
            contentType: contentType,
          ),
        );
        final streamed = await _client.send(request);
        return http.Response.fromStream(streamed);
      },
      auth: auth,
      headers: headers,
      timeout: timeout,
      jsonContentType: false,
    );
  }

  // ---------------------------------------------------------------------------
  // Error-message helpers (NestJS validation `message` may be a String, a
  // List<String>, or accompanied by an Arabic `messageAr`).
  // ---------------------------------------------------------------------------

  static dynamic tryDecodeJson(String body) {
    if (body.isEmpty) return null;
    try {
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }

  static String? _messageFromValue(Object? value) {
    if (value is String) {
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }
    if (value is List) {
      final parts = value
          .map((e) => e.toString().trim())
          .where((s) => s.isNotEmpty)
          .toList();
      return parts.isEmpty ? null : parts.join('; ');
    }
    return null;
  }

  /// Extracts a human-readable message from a decoded API error body.
  /// Honours `messageAr` when the UI locale is Arabic. Returns [fallback]
  /// when the body carries no usable message.
  static String? extractErrorMessage(Object? decoded, {String? fallback}) {
    if (decoded is Map) {
      if (ArabicContentHelper.isArabic) {
        final ar = _messageFromValue(decoded['messageAr']);
        if (ar != null) return ar;
      }
      final message =
          _messageFromValue(decoded['message']) ?? _messageFromValue(decoded['error']);
      if (message != null) return message;
    } else {
      final message = _messageFromValue(decoded);
      if (message != null) return message;
    }
    return fallback;
  }

  static String? errorMessageFromResponse(http.Response response,
          {String? fallback}) =>
      extractErrorMessage(tryDecodeJson(response.body), fallback: fallback);

  /// Localized, exception-free message for transport-level failures
  /// (timeouts, DNS, socket) — never leak the raw exception to the UI.
  static String networkErrorMessage() => ArabicContentHelper.msg(
        'Erreur réseau. Vérifiez votre connexion Internet.',
        'خطأ في الشبكة. تحقق من اتصالك بالإنترنت.',
      );
}
