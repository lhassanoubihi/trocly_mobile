import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import '../core/network/trocly_http.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/constants/api_constants.dart';
import '../core/i18n/app_translations.dart';
import '../core/services/fcm_service.dart';
import 'chat_controller.dart';
import 'cycles_controller.dart';
import 'favorites_controller.dart';
import 'listings_controller.dart';
import 'meeting_controller.dart';
import 'notifications_controller.dart';
import 'offers_controller.dart';
import 'reviews_controller.dart';
import 'wishlist_controller.dart';

String get apiUrl => ApiConstants.baseUrl;

/// Distinguishes a genuinely rejected refresh token (clear the persisted
/// session) from a transient transport/5xx failure (keep it for next launch).
enum TroclyRefreshOutcome { success, rejected, transient }

class AuthController extends GetxController {
  var isLoading = false.obs;
  var userId = ''.obs;
  var email = ''.obs;
  var phone = ''.obs;
  var otp = ''.obs;
  var userName = ''.obs;
  var userPhoto = ''.obs;
  var selectedCity = 'Meknès'.obs;
  var whatsappVerified = false.obs;
  var userRole = 'user'.obs;
  var authToken = ''.obs;
  var refreshToken = ''.obs;
  var errorMessage = ''.obs;

  /// Ephemeral in-memory token for incomplete OTP signups (never persisted as authenticated session).
  String _pendingProfileToken = '';

  /// In-flight refresh shared by concurrent 401s (the API rotates the refresh
  /// token on every use, so parallel refreshes would revoke each other).
  Future<bool>? _inFlightRefresh;

  /// Outcome of the most recent refresh attempt (see [TroclyRefreshOutcome]).
  TroclyRefreshOutcome? lastRefreshOutcome;

  bool get isAdmin => userRole.value.toLowerCase() == 'admin';

  /// Route & arguments to restore immediately after login/registration/OTP
  /// (e.g. returning to the exact listing the guest clicked in the feed).
  String? _pendingRedirectRoute;
  dynamic _pendingRedirectArguments;

  void setPendingRedirect(String route, {dynamic arguments}) {
    if (route.isEmpty || route == '/feed' || route == '/login' || route == '/otp') {
      _pendingRedirectRoute = null;
      _pendingRedirectArguments = null;
      return;
    }
    _pendingRedirectRoute = route;
    _pendingRedirectArguments = arguments;
  }

  void clearPendingRedirect() {
    _pendingRedirectRoute = null;
    _pendingRedirectArguments = null;
  }

  Future<void> completePostAuthNavigation() => _navigateAfterAuth();

  Future<void> _navigateAfterAuth() async {
    final targetRoute = _pendingRedirectRoute;
    final targetArgs = _pendingRedirectArguments;
    clearPendingRedirect();

    if (Get.currentRoute != '/feed') {
      Get.offAllNamed('/feed');
    }
    if (targetRoute != null &&
        targetRoute.isNotEmpty &&
        targetRoute != '/feed' &&
        targetRoute != '/login') {
      await Future<void>.delayed(const Duration(milliseconds: 80));
      Get.toNamed(targetRoute, arguments: targetArgs);
    }
  }

  final storage = const FlutterSecureStorage();

  static const _kAccess = 'trocly_accessToken';
  static const _kRefresh = 'trocly_refreshToken';
  static const _kUserName = 'trocly_userName';
  static const _kUserEmail = 'trocly_userEmail';
  static const _kUserPhone = 'trocly_userPhone';
  static const _kUserId = 'trocly_userId';
  static const _kUserCity = 'trocly_userCity';

  static const Map<String, int> cityIdMap = {
    'Meknès': 1,
    'Fès': 2,
    'Rabat': 3,
    'Casablanca': 4,
    'Marrakech': 5,
    'Tanger': 6,
    'Agadir': 7,
    'Oujda': 8,
    'Kénitra': 9,
    'Tétouan': 10,
  };

  /// Persist JWT tokens securely in FlutterSecureStorage on mobile (never plaintext SharedPreferences),
  /// while keeping non-sensitive profile display fields in SharedPreferences.
  Future<void> _persistSession({
    required String access,
    String? refresh,
    String? id,
    String? name,
    String? mail,
    String? phoneNum,
    String? city,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (kIsWeb) {
        if (access.isNotEmpty) await prefs.setString(_kAccess, access);
        if (refresh != null && refresh.isNotEmpty) {
          await prefs.setString(_kRefresh, refresh);
        }
      } else {
        // Never keep raw JWTs in plaintext SharedPreferences on mobile devices
        await prefs.remove(_kAccess);
        await prefs.remove(_kRefresh);
      }
      if (id != null && id.isNotEmpty) await prefs.setString(_kUserId, id);
      if (name != null && name.isNotEmpty) {
        await prefs.setString(_kUserName, name);
      }
      if (mail != null && mail.isNotEmpty) {
        await prefs.setString(_kUserEmail, mail);
      }
      if (phoneNum != null && phoneNum.isNotEmpty) {
        await prefs.setString(_kUserPhone, phoneNum);
      }
      if (city != null && city.isNotEmpty) {
        await prefs.setString(_kUserCity, city);
      }
    } catch (e) {
      debugPrint('SharedPreferences persist warning: $e');
    }

    if (!kIsWeb) {
      try {
        if (access.isNotEmpty) {
          await storage.write(key: 'accessToken', value: access);
        }
        if (refresh != null && refresh.isNotEmpty) {
          await storage.write(key: 'refreshToken', value: refresh);
        }
        if (name != null && name.isNotEmpty) {
          await storage.write(key: 'userName', value: name);
        }
      } catch (_) {}
    }
  }

  Future<void> _clearSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kAccess);
      await prefs.remove(_kRefresh);
      await prefs.remove(_kUserName);
      await prefs.remove(_kUserEmail);
      await prefs.remove(_kUserPhone);
      await prefs.remove(_kUserId);
      await prefs.remove(_kUserCity);

      // Purge user-scoped caches (favorites ids, offline feed cache, recent
      // searches), including legacy un-namespaced keys, so no per-user data
      // leaks into a guest session or the next account on this device.
      for (final key in prefs.getKeys()) {
        if (key == 'cached_fav_ids' ||
            key == 'trocly_cached_feed' ||
            key == 'recent_searches' ||
            key.startsWith('cached_fav_ids_') ||
            key.startsWith('trocly_cached_feed_') ||
            key.startsWith('recent_searches_')) {
          await prefs.remove(key);
        }
      }
    } catch (_) {}

    if (!kIsWeb) {
      try {
        await storage.delete(key: 'accessToken');
        await storage.delete(key: 'refreshToken');
        await storage.delete(key: 'userName');
      } catch (_) {}
    }
  }

  void _hydrateFromJwt(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return;
      final normalized = base64Url.normalize(parts[1]);
      final payload = jsonDecode(utf8.decode(base64Url.decode(normalized)));
      if (payload is Map) {
        if (payload['sub'] != null && payload['pendingProfile'] != true) {
          userId.value = payload['sub'].toString();
        }
        if (payload['phone'] != null) {
          phone.value = payload['phone'].toString();
        }
        if (payload['email'] != null) {
          email.value = payload['email'].toString();
        }
        if (payload['role'] != null) {
          userRole.value = payload['role'].toString();
        }
      }
    } catch (e) {
      debugPrint('JWT decode warning: $e');
    }
  }

  void _hydrateFromUserMap(Map u) {
    if (u['id'] != null) userId.value = u['id'].toString();
    if (u['displayName'] != null) userName.value = u['displayName'].toString();
    if (u['photo'] != null) userPhoto.value = u['photo'].toString();
    if (u['email'] != null) email.value = u['email'].toString();
    if (u['whatsappNumber'] != null) phone.value = u['whatsappNumber'].toString();
    if (u['role'] != null) userRole.value = u['role'].toString();
    if (u['whatsappVerified'] is bool) {
      whatsappVerified.value = u['whatsappVerified'] as bool;
    }
    if (u['city'] is Map && u['city']['name'] != null) {
      selectedCity.value = u['city']['name'].toString();
    }
  }

  String formatPhone(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'\D'), '');
    if (cleaned.startsWith('0')) {
      return '+212${cleaned.substring(1)}';
    } else if (!cleaned.startsWith('212')) {
      return '+212$cleaned';
    }
    return '+$cleaned';
  }

  // ==================== EMAIL + PASSWORD + 1-TIME WHATSAPP ====================

  /// Register with email + password + Moroccan WhatsApp (verified ONCE via OTP!)
  Future<void> registerWithEmail({
    required String emailInput,
    required String password,
    required String displayName,
    required String phoneNumber,
    required String city,
  }) async {
    isLoading.value = true;
    errorMessage.value = '';
    try {
      final formattedPhone = formatPhone(phoneNumber);
      final response = await TroclyHttp.post(
        '/auth/register',
        auth: false,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'email': emailInput.trim().toLowerCase(),
          'password': password.trim(),
          'displayName': displayName.trim(),
          'phoneNumber': formattedPhone,
          'cityId': cityIdMap[city] ?? 1,
        }),
      );

      final data = response.body.isNotEmpty ? jsonDecode(response.body) : {};
      if (response.statusCode == 200 || response.statusCode == 201) {
        phone.value = (data['phoneNumber'] ?? formattedPhone).toString();
        email.value = emailInput.trim().toLowerCase();
        userName.value = displayName.trim();
        selectedCity.value = city;

        if (data['requiresWhatsappVerification'] == true) {
          Get.snackbar(
            'otp_step'.tr,
            TroclyHttp.extractErrorMessage(data) ??
                ArabicContentHelper.msg(
                  'Vérifiez votre WhatsApp une seule fois.',
                  'تحقق من واتساب لمرة واحدة.',
                ),
          );
          Get.toNamed('/otp');
        } else if (data['accessToken'] != null) {
          await _applyAuthSuccess(data);
        }
      } else {
        errorMessage.value = TroclyHttp.extractErrorMessage(data) ??
            ArabicContentHelper.msg(
              'Impossible de créer le compte.',
              'تعذر إنشاء الحساب.',
            );
        Get.snackbar('error'.tr, errorMessage.value);
      }
    } catch (e) {
      errorMessage.value = ArabicContentHelper.msg('Erreur réseau. Vérifiez votre connexion Internet.', 'خطأ في الشبكة. تحقق من اتصالك بالإنترنت.');
      Get.snackbar('error'.tr, errorMessage.value);
    } finally {
      isLoading.value = false;
    }
  }

  /// Login with Email + Password (ZERO WhatsApp OTP once verified!)
  Future<void> loginWithEmail(String emailInput, String password) async {
    isLoading.value = true;
    errorMessage.value = '';
    try {
      final response = await TroclyHttp.post(
        '/auth/login',
        auth: false,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'email': emailInput.trim().toLowerCase(),
          'password': password.trim(),
        }),
      );

      final data = response.body.isNotEmpty ? jsonDecode(response.body) : {};
      if (response.statusCode == 200 || response.statusCode == 201) {
        if (data['requiresWhatsappVerification'] == true) {
          phone.value = (data['phoneNumber'] ?? '').toString();
          email.value = emailInput.trim().toLowerCase();
          Get.snackbar(
            'otp_step'.tr,
            TroclyHttp.extractErrorMessage(data) ??
                ArabicContentHelper.msg(
                  'Vérifiez votre WhatsApp une seule fois.',
                  'تحقق من واتساب لمرة واحدة.',
                ),
          );
          Get.toNamed('/otp');
          return;
        }
        await _applyAuthSuccess(data);
      } else {
        errorMessage.value = TroclyHttp.extractErrorMessage(data) ??
            ArabicContentHelper.msg(
              'E-mail ou mot de passe incorrect.',
              'البريد الإلكتروني أو كلمة المرور غير صحيحة.',
            );
        Get.snackbar('error'.tr, errorMessage.value);
      }
    } catch (e) {
      errorMessage.value = ArabicContentHelper.msg('Erreur réseau. Vérifiez votre connexion Internet.', 'خطأ في الشبكة. تحقق من اتصالك بالإنترنت.');
      Get.snackbar('error'.tr, errorMessage.value);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> _applyAuthSuccess(Map data, {bool navigate = true}) async {
    final token = (data['accessToken'] ?? '').toString();
    final rt = (data['refreshToken'] ?? '').toString();
    authToken.value = token;
    if (rt.isNotEmpty) refreshToken.value = rt;

    if (token.isNotEmpty) _hydrateFromJwt(token);
    if (data['user'] is Map) {
      _hydrateFromUserMap(data['user'] as Map);
    }

    await _persistSession(
      access: authToken.value,
      refresh: refreshToken.value,
      id: userId.value,
      name: userName.value,
      mail: email.value,
      phoneNum: phone.value,
      city: selectedCity.value,
    );

    FcmService.initAndSyncToken();
    if (navigate) {
      if (phone.value.trim().isEmpty) {
        Get.offAllNamed('/complete-profile');
        return;
      }
      await _navigateAfterAuth();
    }
  }

  /// Update own displayName, city, avatar photo or Moroccan WhatsApp via PATCH /users/me
  Future<bool> updateOwnProfile({
    required String displayName,
    required String city,
    String? photoUrl,
    String? whatsappNumber,
  }) async {
    if (authToken.value.isEmpty) return false;
    isLoading.value = true;
    errorMessage.value = '';
    try {
      final resp = await TroclyHttp.patch(
        '/users/me',
        body: jsonEncode({
          'displayName': displayName.trim(),
          'cityId': cityIdMap[city] ?? 1,
          if (photoUrl != null && photoUrl.trim().isNotEmpty)
            'photo': photoUrl.trim(),
          if (whatsappNumber != null && whatsappNumber.trim().isNotEmpty)
            'whatsappNumber': whatsappNumber.trim(),
        }),
      );
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        if (data is Map) {
          _hydrateFromUserMap(data);
          await _persistSession(
            access: authToken.value,
            refresh: refreshToken.value,
            id: userId.value,
            name: userName.value,
            mail: email.value,
            phoneNum: phone.value,
            city: selectedCity.value,
          );
        }
        return true;
      }
      final err = resp.body.isNotEmpty ? jsonDecode(resp.body) : {};
      errorMessage.value = TroclyHttp.extractErrorMessage(err) ?? 'Mise à jour impossible.';
    } catch (e) {
      errorMessage.value = ArabicContentHelper.msg('Erreur réseau. Vérifiez votre connexion Internet.', 'خطأ في الشبكة. تحقق من اتصالك بالإنترنت.');
    } finally {
      isLoading.value = false;
    }
    return false;
  }

  /// 1-Click Google Sign-In (zero password, zero OTP, honors pending redirect!)
  Future<bool> signInWithGoogle({
    required String emailInput,
    String? displayName,
    String? idToken,
    String? accessToken,
    String? photoUrl,
    bool navigate = true,
  }) async {
    isLoading.value = true;
    errorMessage.value = '';
    try {
      final response = await TroclyHttp.post(
        '/auth/google',
        auth: false,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'email': emailInput.trim().toLowerCase(),
          if (displayName != null && displayName.trim().isNotEmpty)
            'displayName': displayName.trim(),
          if (idToken != null && idToken.isNotEmpty) 'idToken': idToken,
          if (accessToken != null && accessToken.isNotEmpty)
            'accessToken': accessToken,
          if (photoUrl != null && photoUrl.isNotEmpty) 'photoUrl': photoUrl,
          'cityId': cityIdMap[selectedCity.value] ?? 1,
        }),
      );

      final data = response.body.isNotEmpty ? jsonDecode(response.body) : {};
      if (response.statusCode == 200 || response.statusCode == 201) {
        await _applyAuthSuccess(data, navigate: navigate);
        return true;
      }
      errorMessage.value =
          TroclyHttp.extractErrorMessage(data) ?? 'Échec de connexion avec Google.';
      return false;
    } catch (e) {
      errorMessage.value = ArabicContentHelper.msg('Erreur réseau. Vérifiez votre connexion Internet.', 'خطأ في الشبكة. تحقق من اتصالك بالإنترنت.');
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  /// Step 1 of Forgotten Password: request a 6-digit reset OTP sent via WhatsApp
  Future<Map<String, dynamic>> forgotPassword(String emailInput) async {
    final cleanEmail = emailInput.trim().toLowerCase();
    try {
      final response = await TroclyHttp.post(
        '/auth/forgot-password',
        auth: false,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': cleanEmail}),
      );
      final data = response.body.isNotEmpty ? jsonDecode(response.body) : {};
      if (response.statusCode == 200 || response.statusCode == 201) {
        return {
          'ok': true,
          'message': TroclyHttp.extractErrorMessage(data) ??
              'Code envoyé sur votre WhatsApp.',
          'messageAr': data['messageAr']?.toString() ??
              'تم إرسال الرمز إلى واتساب الخاص بك.',
          'maskedPhone': data['maskedPhone']?.toString() ?? '',
        };
      }
      return {
        'ok': false,
        'message': TroclyHttp.extractErrorMessage(data) ??
            'Aucun compte trouvé avec cet e-mail.',
      };
    } catch (e) {
      return {'ok': false, 'message': ArabicContentHelper.msg('Erreur réseau. Vérifiez votre connexion Internet.', 'خطأ في الشبكة. تحقق من اتصالك بالإنترنت.')};
    }
  }

  /// Step 2 of Forgotten Password: verify WhatsApp OTP and save new password
  Future<Map<String, dynamic>> resetPassword({
    required String emailInput,
    required String code,
    required String newPassword,
  }) async {
    try {
      final response = await TroclyHttp.post(
        '/auth/reset-password',
        auth: false,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'email': emailInput.trim().toLowerCase(),
          'code': code.trim(),
          'newPassword': newPassword.trim(),
        }),
      );
      final data = response.body.isNotEmpty ? jsonDecode(response.body) : {};
      if (response.statusCode == 200 || response.statusCode == 201) {
        return {
          'ok': true,
          'message': TroclyHttp.extractErrorMessage(data) ??
              'Mot de passe réinitialisé avec succès !',
          'messageAr': data['messageAr']?.toString() ??
              'تم تغيير كلمة المرور بنجاح!',
        };
      }
      return {
        'ok': false,
        'message': TroclyHttp.extractErrorMessage(data) ??
            'Code invalide ou expiré.',
      };
    } catch (e) {
      return {'ok': false, 'message': ArabicContentHelper.msg('Erreur réseau. Vérifiez votre connexion Internet.', 'خطأ في الشبكة. تحقق من اتصالك بالإنترنت.')};
    }
  }

  // ==================== OTP ENDPOINTS ====================

  Future<void> sendOTP(String phoneNumber) async {
    isLoading.value = true;
    errorMessage.value = '';
    try {
      final formattedPhone = formatPhone(phoneNumber);
      final response = await TroclyHttp.post(
        '/auth/send-otp',
        auth: false,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'phoneNumber': formattedPhone}),
      );

      if (response.statusCode == 201 || response.statusCode == 200) {
        phone.value = formattedPhone;
        Get.snackbar(
          'success'.tr,
          ArabicContentHelper.msg(
            'Vérifiez votre WhatsApp pour le code à 6 chiffres.',
            'تحقق من واتساب للحصول على الرمز المكوّن من 6 أرقام.',
          ),
        );
        if (Get.currentRoute != '/otp') {
          Get.toNamed('/otp');
        }
      } else {
        final error = jsonDecode(response.body);
        errorMessage.value =
            TroclyHttp.extractErrorMessage(error) ?? 'Échec d\'envoi du code';
        Get.snackbar('error'.tr, errorMessage.value);
      }
    } catch (e) {
      errorMessage.value = ArabicContentHelper.msg('Erreur réseau. Vérifiez votre connexion Internet.', 'خطأ في الشبكة. تحقق من اتصالك بالإنترنت.');
      Get.snackbar('error'.tr, errorMessage.value);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> verifyOTP(String code) async {
    isLoading.value = true;
    errorMessage.value = '';
    try {
      final response = await TroclyHttp.post(
        '/auth/verify-otp',
        auth: false,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'phoneNumber': phone.value,
          'code': code,
        }),
      );

      if (response.statusCode == 201 || response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final token = (data['accessToken'] ?? data['tempToken'] ?? '').toString();

        if (data['isNewUser'] == true || data['requiresProfile'] == true) {
          // Keep temporary onboarding token in memory only so Back navigation cannot bypass profile completion
          _pendingProfileToken = token;
          Get.toNamed('/complete-profile');
          return;
        }

        _pendingProfileToken = '';
        authToken.value = token;
        if (token.isNotEmpty) _hydrateFromJwt(token);

        if (data['refreshToken'] != null) {
          refreshToken.value = data['refreshToken'].toString();
        }

        if (data['user'] is Map) {
          _hydrateFromUserMap(data['user'] as Map);
        }

        await _persistSession(
          access: authToken.value,
          refresh: refreshToken.value,
          id: userId.value,
          name: userName.value,
          mail: email.value,
          phoneNum: phone.value,
          city: selectedCity.value,
        );

        whatsappVerified.value = true;
        FcmService.initAndSyncToken();
        await _navigateAfterAuth();
      } else {
        final error = jsonDecode(response.body);
        errorMessage.value = TroclyHttp.extractErrorMessage(error) ?? 'Code invalide';
        Get.snackbar('error'.tr, errorMessage.value);
      }
    } catch (e) {
      errorMessage.value = ArabicContentHelper.msg('Erreur réseau. Vérifiez votre connexion Internet.', 'خطأ في الشبكة. تحقق من اتصالك بالإنترنت.');
      Get.snackbar('error'.tr, errorMessage.value);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> completeProfile() async {
    isLoading.value = true;
    errorMessage.value = '';

    if (userName.value.trim().isEmpty) {
      errorMessage.value = 'Veuillez entrer votre nom d\'affichage';
      Get.snackbar('error'.tr, errorMessage.value);
      isLoading.value = false;
      return;
    }

    try {
      final bearer =
          _pendingProfileToken.isNotEmpty ? _pendingProfileToken : authToken.value;
      final response = await TroclyHttp.post(
        '/auth/complete-profile',
        auth: false,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $bearer',
        },
        body: jsonEncode({
          'displayName': userName.value.trim(),
          'cityId': cityIdMap[selectedCity.value] ?? 1,
        }),
      );

      if (response.statusCode == 201 || response.statusCode == 200) {
        _pendingProfileToken = '';
        final data = jsonDecode(response.body);
        await _applyAuthSuccess(data);
      } else {
        final error = jsonDecode(response.body);
        errorMessage.value = TroclyHttp.extractErrorMessage(error) ??
            'Impossible de finaliser le profil';
        Get.snackbar('error'.tr, errorMessage.value);
      }
    } catch (e) {
      errorMessage.value = ArabicContentHelper.msg('Erreur réseau. Vérifiez votre connexion Internet.', 'خطأ في الشبكة. تحقق من اتصالك بالإنترنت.');
      Get.snackbar('error'.tr, errorMessage.value);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> logout() async {
    final rt = refreshToken.value;
    try {
      if (rt.isNotEmpty) {
        await TroclyHttp.post(
          '/auth/logout',
          auth: false,
          body: {'refreshToken': rt},
          timeout: const Duration(seconds: 5),
        );
      }
    } catch (_) {
      // Local logout must always proceed, even if the server is unreachable
      // or the refresh-token revocation request fails/times out.
    } finally {
      authToken.value = '';
      refreshToken.value = '';
      _pendingProfileToken = '';
      userId.value = '';
      userName.value = '';
      userPhoto.value = '';
      email.value = '';
      phone.value = '';
      userRole.value = 'user';
      whatsappVerified.value = false;
      clearPendingRedirect();
      await _clearSession();

      // Purge user-scoped state across active GetX controllers so a subsequent sign-in never sees stale data
      try {
        if (Get.isRegistered<ChatController>()) {
          final c = Get.find<ChatController>();
          c.disconnect();
          c.messages.clear();
          c.conversations.clear();
          c.typingUsers.clear();
        }
        if (Get.isRegistered<OffersController>()) {
          final o = Get.find<OffersController>();
          o.receivedOffers.clear();
          o.sentOffers.clear();
        }
        if (Get.isRegistered<MeetingController>()) {
          final m = Get.find<MeetingController>();
          m.myMeetings.clear();
          m.offerMeetings.clear();
          m.currentMeeting.value = null;
        }
        if (Get.isRegistered<CyclesController>()) {
          final cy = Get.find<CyclesController>();
          cy.discoveredCycles.clear();
          cy.myCycles.clear();
          cy.activeCycle.value = null;
        }
        if (Get.isRegistered<NotificationsController>()) {
          final n = Get.find<NotificationsController>();
          n.notifications.clear();
          n.unreadCount.value = 0;
        }
        if (Get.isRegistered<FavoritesController>()) {
          final f = Get.find<FavoritesController>();
          f.favoriteIds.clear();
          f.favoriteListings.clear();
        }
        if (Get.isRegistered<WishlistController>()) {
          final w = Get.find<WishlistController>();
          w.wishlists.clear();
          w.recommendations.clear();
        }
        if (Get.isRegistered<ReviewsController>()) {
          Get.find<ReviewsController>().userStats.value = null;
        }
        if (Get.isRegistered<ListingsController>()) {
          final l = Get.find<ListingsController>();
          l.myListings.clear();
          l.smartMatches.clear();
          l.blockedUserIds.clear();
        }
      } catch (e) {
        debugPrint('Cross-controller logout cleanup warning: $e');
      }
    }

    Get.offAllNamed('/feed');
  }

  /// Refreshes the access token, deduplicating concurrent callers onto a
  /// single in-flight request. The API rotates (revokes) the refresh token
  /// on every use, so parallel refreshes with the same token would fail.
  Future<bool> refreshAccessToken() {
    final running = _inFlightRefresh;
    if (running != null) return running;
    late final Future<bool> future;
    future = _refreshAccessTokenInternal().whenComplete(() {
      if (identical(_inFlightRefresh, future)) _inFlightRefresh = null;
    });
    _inFlightRefresh = future;
    return future;
  }

  Future<bool> _refreshAccessTokenInternal() async {
    final rt = refreshToken.value;
    if (rt.isEmpty) {
      lastRefreshOutcome = TroclyRefreshOutcome.rejected;
      return false;
    }
    try {
      final resp = await TroclyHttp.post(
        '/auth/refresh',
        auth: false,
        body: {'refreshToken': rt},
      );
      if (resp.statusCode == 200 || resp.statusCode == 201) {
        final data = TroclyHttp.tryDecodeJson(resp.body);
        if (data is Map && data['accessToken'] != null) {
          authToken.value = data['accessToken'].toString();
          _hydrateFromJwt(authToken.value);
          if (data['refreshToken'] != null) {
            refreshToken.value = data['refreshToken'].toString();
          }
          if (data['user'] is Map) {
            _hydrateFromUserMap(data['user'] as Map);
          }
          // Persist the rotated refresh token IMMEDIATELY: the server has
          // already revoked the previous one, so delaying risks data loss.
          await _persistSession(
            access: authToken.value,
            refresh: refreshToken.value,
            id: userId.value,
            name: userName.value,
            mail: email.value,
            phoneNum: phone.value,
            city: selectedCity.value,
          );
          lastRefreshOutcome = TroclyRefreshOutcome.success;
          return true;
        }
        // Malformed success payload: keep the persisted session untouched.
        lastRefreshOutcome = TroclyRefreshOutcome.transient;
        return false;
      }
      lastRefreshOutcome = (resp.statusCode == 401 || resp.statusCode == 403)
          ? TroclyRefreshOutcome.rejected
          : TroclyRefreshOutcome.transient;
      return false;
    } catch (e) {
      debugPrint('refreshAccessToken warning: $e');
      lastRefreshOutcome = TroclyRefreshOutcome.transient;
      return false;
    }
  }

  bool _isJwtExpiringSoon(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return false;
      final payload = jsonDecode(
          utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
      if (payload is Map && payload['exp'] is int) {
        final expMs = (payload['exp'] as int) * 1000;
        return DateTime.now().millisecondsSinceEpoch > (expMs - 90000);
      }
    } catch (_) {}
    return false;
  }

  /// Restore persistent session on app start (Web + Android + iOS) without ever asking for OTP again!
  Future<void> loadStoredToken() async {
    try {
      String? token;
      String? rt;
      String? savedName;
      String? savedEmail;
      String? savedPhone;
      String? savedId;
      String? savedCity;

      // 1. On mobile, read JWTs primarily from FlutterSecureStorage and migrate/purge any legacy plaintext tokens
      try {
        final prefs = await SharedPreferences.getInstance();
        savedName = prefs.getString(_kUserName);
        savedEmail = prefs.getString(_kUserEmail);
        savedPhone = prefs.getString(_kUserPhone);
        savedId = prefs.getString(_kUserId);
        savedCity = prefs.getString(_kUserCity);

        if (kIsWeb) {
          token = prefs.getString(_kAccess);
          rt = prefs.getString(_kRefresh);
        } else {
          token = await storage.read(key: 'accessToken');
          rt = await storage.read(key: 'refreshToken');
          savedName ??= await storage.read(key: 'userName');

          final legacyAccess = prefs.getString(_kAccess);
          final legacyRefresh = prefs.getString(_kRefresh);
          if ((token == null || token.isEmpty) &&
              legacyAccess != null &&
              legacyAccess.isNotEmpty) {
            token = legacyAccess;
            await storage.write(key: 'accessToken', value: legacyAccess);
          }
          if ((rt == null || rt.isEmpty) &&
              legacyRefresh != null &&
              legacyRefresh.isNotEmpty) {
            rt = legacyRefresh;
            await storage.write(key: 'refreshToken', value: legacyRefresh);
          }
          if (legacyAccess != null || legacyRefresh != null) {
            await prefs.remove(_kAccess);
            await prefs.remove(_kRefresh);
          }
        }
      } catch (_) {}

      if (rt != null && rt.isNotEmpty) refreshToken.value = rt;
      if (savedName != null && savedName.isNotEmpty) userName.value = savedName;
      if (savedEmail != null && savedEmail.isNotEmpty) email.value = savedEmail;
      if (savedPhone != null && savedPhone.isNotEmpty) phone.value = savedPhone;
      if (savedId != null && savedId.isNotEmpty) userId.value = savedId;
      if (savedCity != null && savedCity.isNotEmpty) {
        selectedCity.value = savedCity;
      }

      if (token != null && token.isNotEmpty) {
        authToken.value = token;
        _hydrateFromJwt(token);
        if (_isJwtExpiringSoon(token)) {
          final hasRefresh = refreshToken.value.isNotEmpty;
          if (!hasRefresh) lastRefreshOutcome = TroclyRefreshOutcome.rejected;
          final refreshed =
              hasRefresh ? await refreshAccessToken() : false;
          if (!refreshed) {
            if (lastRefreshOutcome == TroclyRefreshOutcome.transient) {
              // Network/5xx failure at startup: keep the persisted session
              // (refresh token included) for the next launch instead of
              // logging the user out. Only drop the stale access token
              // from memory; storage remains untouched.
              authToken.value = '';
            } else {
              // Genuinely rejected (revoked/expired/suspended): clear the
              // zombie expired session cleanly.
              authToken.value = '';
              refreshToken.value = '';
              userId.value = '';
              userRole.value = 'user';
              await _clearSession();
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Error loading token: $e');
    }
  }
}
