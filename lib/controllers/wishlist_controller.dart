import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'auth_controller.dart';
import 'listings_controller.dart';
import '../core/i18n/app_translations.dart';
import '../core/network/trocly_http.dart';

class WishlistItemModel {
  final String id;
  final String title;
  final String? titleAr;
  final String? category;
  final int priority;
  final DateTime createdAt;

  WishlistItemModel({
    required this.id,
    required this.title,
    this.titleAr,
    this.category,
    this.priority = 2,
    required this.createdAt,
  });

  String get localizedTitle {
    if (ArabicContentHelper.isArabic &&
        titleAr != null &&
        titleAr!.trim().isNotEmpty) {
      return titleAr!.trim();
    }
    return title;
  }

  factory WishlistItemModel.fromJson(Map<String, dynamic> json) {
    return WishlistItemModel(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      titleAr: (json['titleAr'] ?? json['title_ar'])?.toString(),
      category: json['category']?.toString(),
      priority: json['priority'] is int ? json['priority'] : 2,
      createdAt: json['createdAt'] != null
          ? (DateTime.tryParse(json['createdAt'].toString()) ?? DateTime.now())
          : DateTime.now(),
    );
  }
}

class WishlistController extends GetxController {
  final wishlists = <WishlistItemModel>[].obs;
  final recommendations = <ListingModel>[].obs;
  final isLoading = false.obs;
  final isSaving = false.obs;
  final errorMessage = ''.obs;

  AuthController get _auth => Get.find<AuthController>();

  Future<void> loadAll() async {
    if (_auth.authToken.value.isEmpty) return;
    isLoading.value = true;
    try {
      await Future.wait([fetchMyWishlists(), fetchRecommendations()]);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> fetchMyWishlists() async {
    if (_auth.authToken.value.isEmpty) return;
    try {
      final res = await TroclyHttp.get('/wishlists/me');
      if (res.statusCode == 200) {
        final List data = jsonDecode(res.body);
        wishlists.value = data.map((e) => WishlistItemModel.fromJson(e)).toList();
      }
    } catch (e) {
      debugPrint('fetchMyWishlists warning: $e');
    }
  }

  Future<void> fetchRecommendations() async {
    if (_auth.authToken.value.isEmpty) return;
    try {
      final res = await TroclyHttp.get('/wishlists/recommendations?limit=12');
      if (res.statusCode == 200) {
        final List data = jsonDecode(res.body);
        recommendations.value = data.map((e) => ListingModel.fromJson(e)).toList();
      }
    } catch (e) {
      debugPrint('fetchRecommendations warning: $e');
    }
  }

  Future<bool> addWishlist({
    required String title,
    String? category,
    int priority = 2,
  }) async {
    isSaving.value = true;
    errorMessage.value = '';
    try {
      final res = await TroclyHttp.post(
        '/wishlists',
        body: {
          'title': title.trim(),
          if (category != null && category.isNotEmpty) 'category': category,
          'priority': priority,
        },
      );
      if (res.statusCode == 200 || res.statusCode == 201) {
        await loadAll();
        if (Get.isRegistered<ListingsController>()) {
          Get.find<ListingsController>().fetchSmartMatches();
        }
        return true;
      } else {
        final body = res.body.isNotEmpty ? jsonDecode(res.body) : {};
        errorMessage.value = TroclyHttp.extractErrorMessage(body) ?? 'Action refusée.';
        Get.snackbar('error'.tr, errorMessage.value);
        return false;
      }
    } catch (e) {
      errorMessage.value = ArabicContentHelper.msg('Erreur réseau. Vérifiez votre connexion Internet.', 'خطأ في الشبكة. تحقق من اتصالك بالإنترنت.');
      Get.snackbar('error'.tr, errorMessage.value);
      return false;
    } finally {
      isSaving.value = false;
    }
  }

  Future<void> deleteWishlist(String id) async {
    try {
      final res = await TroclyHttp.delete('/wishlists/${Uri.encodeComponent(id)}');
      if (res.statusCode == 200) {
        wishlists.removeWhere((w) => w.id == id);
        await fetchRecommendations();
      }
    } catch (_) {}
  }
}
