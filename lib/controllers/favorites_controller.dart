import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'auth_controller.dart';
import 'listings_controller.dart';
import '../core/i18n/app_translations.dart';
import '../core/network/trocly_http.dart';

/// Phase 1.3 — Contrôleur des Favoris (synchronisé PostgreSQL + cache local hors-ligne)
///
/// The on-disk cache is namespaced per account (`cached_fav_ids_v1_<uid>`,
/// guest while signed out) and purged on logout, so favorites never leak
/// across accounts. Optimistic toggles roll back when the server sync fails.
class FavoritesController extends GetxController {
  final favoriteIds = <String>{}.obs;
  final favoriteListings = <ListingModel>[].obs;
  final isLoading = false.obs;

  AuthController get _auth => Get.find<AuthController>();

  bool get _isSignedIn => _auth.authToken.value.isNotEmpty;

  String get _cacheUserId {
    final uid = _auth.userId.value.trim();
    return uid.isNotEmpty ? uid : 'guest';
  }

  String get _cacheKey => 'cached_fav_ids_v1_$_cacheUserId';

  bool isFavorite(String listingId) => favoriteIds.contains(listingId);

  Future<void> _persistCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_cacheKey, favoriteIds.toList());
    } catch (_) {}
  }

  /// Clears in-memory favorites and every persisted favorites cache
  /// (current-user namespace, other namespaces, and the legacy global key).
  Future<void> clearUserCache() async {
    favoriteIds.clear();
    favoriteListings.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys()) {
        if (key == 'cached_fav_ids' || key.startsWith('cached_fav_ids_')) {
          await prefs.remove(key);
        }
      }
    } catch (_) {}
  }

  Future<void> loadFavorites() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // The legacy global cache was shared across accounts: drop it.
      await prefs.remove('cached_fav_ids');
      // Only restore the cache belonging to the current account (or guest).
      // A signed-in session whose userId is not hydrated yet must not read
      // the guest cache.
      if (!_isSignedIn || _auth.userId.value.trim().isNotEmpty) {
        final cached = prefs.getStringList(_cacheKey) ?? [];
        if (cached.isNotEmpty) favoriteIds.addAll(cached);
      }
    } catch (_) {}

    if (!_isSignedIn) return;
    isLoading.value = true;
    try {
      final resp = await TroclyHttp.get('/favorites');
      if (resp.statusCode == 200) {
        final decoded = TroclyHttp.tryDecodeJson(resp.body);
        final List data = decoded is List ? decoded : const [];
        final parsed = data
            .whereType<Map>()
            .map((e) => ListingModel.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        favoriteListings.value = parsed;
        favoriteIds
          ..clear()
          ..addAll(parsed.map((e) => e.id));
        await _persistCache();
      }
    } catch (e) {
      debugPrint('loadFavorites error: $e');
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> toggleFavorite(ListingModel item) async {
    final wasFavorite = favoriteIds.contains(item.id);
    final previousIds = favoriteIds.toSet();
    final previousListings = favoriteListings.toList();

    // Optimistic update
    if (wasFavorite) {
      favoriteIds.remove(item.id);
      favoriteListings.removeWhere((l) => l.id == item.id);
    } else {
      favoriteIds.add(item.id);
      if (!favoriteListings.any((l) => l.id == item.id)) {
        favoriteListings.insert(0, item);
      }
    }
    favoriteIds.refresh();
    await _persistCache();

    // Guests keep the local-only optimistic state (no server sync).
    if (!_isSignedIn) return;

    Future<void> rollback() async {
      favoriteIds
        ..clear()
        ..addAll(previousIds);
      favoriteListings.value = previousListings;
      favoriteIds.refresh();
      await _persistCache();
    }

    try {
      final resp = wasFavorite
          ? await TroclyHttp.delete(
              '/favorites/${Uri.encodeComponent(item.id)}')
          : await TroclyHttp.post(
              '/favorites/${Uri.encodeComponent(item.id)}');
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        await rollback();
        Get.snackbar(
          ArabicContentHelper.msg('Action impossible', 'تعذّر تنفيذ العملية'),
          TroclyHttp.errorMessageFromResponse(
                resp,
                fallback: ArabicContentHelper.msg(
                  'Vos favoris n\'ont pas pu être synchronisés.',
                  'تعذّرت مزامنة المفضلة.',
                ),
              ) ??
              '',
        );
        return;
      }
      // Reconcile with the server-reported state when provided
      // (`{favorited, listingId}`): if it disagrees with the optimistic
      // result, restore the previous state.
      final data = TroclyHttp.tryDecodeJson(resp.body);
      final serverFavorited = data is Map ? data['favorited'] : null;
      if (serverFavorited is bool && serverFavorited == wasFavorite) {
        await rollback();
      }
    } catch (e) {
      debugPrint('toggleFavorite sync error: $e');
      await rollback();
      Get.snackbar(
        ArabicContentHelper.msg('Erreur réseau', 'خطأ في الشبكة'),
        TroclyHttp.networkErrorMessage(),
      );
    }
  }
}
