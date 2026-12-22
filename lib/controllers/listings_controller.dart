import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../core/network/trocly_http.dart';
import 'package:http_parser/http_parser.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'auth_controller.dart';
import '../core/constants/api_constants.dart';
import '../core/i18n/app_translations.dart';

String get apiUrl => ApiConstants.baseUrl;

// Model City
class CityModel {
  final int id;
  final String name;

  CityModel({required this.id, required this.name});

  String get localizedName => ArabicContentHelper.translateCity(name);

  factory CityModel.fromJson(Map<String, dynamic> json) {
    return CityModel(
      id: json['id'] is int ? json['id'] : int.parse(json['id'].toString()),
      name: json['name'] ?? '',
    );
  }
}

// Model Listing
class ListingModel {
  String id;
  String title;
  String? titleAr;
  String description;
  String? descriptionAr;
  List<String> wishesAr;
  String category;
  String condition;
  double estimatedValue;
  String city;
  int? cityId;
  List<String> photos;
  String status;
  String? rejectionReason;
  String userId;
  String? userName;
  Map<String, dynamic> attributes;
  int? matchScore;
  String? matchReason;

  ListingModel({
    required this.id,
    required this.title,
    this.titleAr,
    required this.description,
    this.descriptionAr,
    this.wishesAr = const [],
    required this.category,
    required this.condition,
    required this.estimatedValue,
    required this.city,
    this.cityId,
    required this.photos,
    required this.status,
    this.rejectionReason,
    required this.userId,
    this.userName,
    this.attributes = const {},
    this.matchScore,
    this.matchReason,
  });

  List<String> get wishes {
    final w = attributes['wishes'];
    if (w is List) {
      return w.map((e) => e.toString()).where((s) => s.trim().isNotEmpty).toList();
    }
    return const [];
  }

  String? get neighborhood {
    final n = attributes['neighborhood'];
    final s = n?.toString().trim();
    return (s != null && s.isNotEmpty) ? s : null;
  }

  String? get gender {
    final g = attributes['gender']?.toString().trim().toLowerCase();
    return (g != null && g.isNotEmpty) ? g : null;
  }

  String? get size {
    final s = attributes['size']?.toString().trim().toUpperCase();
    return (s != null && s.isNotEmpty) ? s : null;
  }

  String? get campus {
    final c = attributes['campus']?.toString().trim();
    return (c != null && c.isNotEmpty) ? c : null;
  }

  String? get localizedGender {
    final g = gender;
    if (g == null) return null;
    final isAr = ArabicContentHelper.isArabic;
    switch (g) {
      case 'femme':
        return isAr ? 'نساء' : 'Femme';
      case 'homme':
        return isAr ? 'رجال' : 'Homme';
      case 'enfant':
        return isAr ? 'أطفال' : 'Enfant';
      case 'unisexe':
        return isAr ? 'للجنسين' : 'Unisexe';
      default:
        return g;
    }
  }

  String? get fashionBadge {
    final parts = <String>[
      if (localizedGender != null) localizedGender!,
      if (size != null) size!,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  double? get lat {
    final v = attributes['lat'];
    return v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '');
  }

  double? get lng {
    final v = attributes['lng'];
    return v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '');
  }

  String get localizedTitle {
    if (ArabicContentHelper.isArabic &&
        titleAr != null &&
        titleAr!.trim().isNotEmpty) {
      return titleAr!.trim();
    }
    return title;
  }

  String get localizedDescription {
    if (ArabicContentHelper.isArabic &&
        descriptionAr != null &&
        descriptionAr!.trim().isNotEmpty) {
      return descriptionAr!.trim();
    }
    return description;
  }

  List<String> get localizedWishes {
    if (ArabicContentHelper.isArabic && wishesAr.isNotEmpty) {
      return wishesAr;
    }
    return wishes;
  }

  String get wishSummary => wishes.isNotEmpty ? wishes.join(', ') : 'Ouvert aux propositions';

  String get localizedWishSummary {
    final list = localizedWishes;
    if (list.isNotEmpty) return list.join('، ');
    return ArabicContentHelper.isArabic ? 'مفتوح للمقايضة' : 'Ouvert aux propositions';
  }

  String get localizedCity => ArabicContentHelper.translateCity(city);
  String get localizedCategory => ArabicContentHelper.translateCategory(category);
  String get localizedCondition => ArabicContentHelper.translateCondition(condition);

  factory ListingModel.fromJson(Map<String, dynamic> json) {
    final rawPhotos = List<String>.from(json['photos'] ?? []);
    final fullPhotos = rawPhotos.map((url) {
      if (url.startsWith('http://') || url.startsWith('https://')) {
        return url;
      }
      return '$apiUrl$url';
    }).toList();

    final rawAttrs = json['attributes'];
    final parsedAttrs = rawAttrs is Map
        ? Map<String, dynamic>.from(rawAttrs)
        : <String, dynamic>{};

    final rawWishesAr = json['wishesAr'] ?? json['wishes_ar'];
    final parsedWishesAr = rawWishesAr is List
        ? rawWishesAr.map((e) => e.toString()).where((s) => s.trim().isNotEmpty).toList()
        : <String>[];

    return ListingModel(
      id: json['id']?.toString() ?? '',
      title: json['title'] ?? '',
      titleAr: (json['titleAr'] ?? json['title_ar'])?.toString(),
      description: json['description'] ?? '',
      descriptionAr: (json['descriptionAr'] ?? json['description_ar'])?.toString(),
      wishesAr: parsedWishesAr,
      category: json['category'] ?? '',
      condition: json['condition'] ?? '',
      estimatedValue: json['estimatedValue'] != null
          ? double.tryParse(json['estimatedValue'].toString()) ?? 0.0
          : 0.0,
      city: json['city'] is Map
          ? (json['city']['name']?.toString() ?? 'Inconnue')
          : (json['city']?.toString() ?? 'Inconnue'),
      cityId: json['city'] is Map && json['city']['id'] is int
          ? json['city']['id'] as int
          : (json['cityId'] is int ? json['cityId'] as int : null),
      photos: fullPhotos,
      status: json['status'] ?? 'active',
      rejectionReason: (json['rejectionReason'] ?? json['rejection_reason'])?.toString(),
      userId: json['user']?['id']?.toString() ?? '',
      userName: json['user']?['displayName'],
      attributes: parsedAttrs,
      matchScore: json['matchScore'] is int ? json['matchScore'] : null,
      matchReason: json['matchReason']?.toString(),
    );
  }
}

class ListingsController extends GetxController {
  var listings = <ListingModel>[].obs;
  var myListings = <ListingModel>[].obs;
  var smartMatches = <ListingModel>[].obs;
  var isLoading = false.obs;
  var isLoadingMore = false.obs;
  var isMyListingsLoading = false.obs;
  var currentPage = 1.obs;
  var hasMore = true.obs;

  /// Server-side matching count from `GET /listings` (`{total}`), used for
  /// pagination instead of deriving `hasMore` from the local page length.
  final totalListings = 0.obs;

  // --- Centralized feed query state: page 1 establishes it, pagination
  // reuses it, so infinite scroll always keeps the same filters. ---
  int? _feedCityId;
  String? _feedCategory;
  String? _feedCondition;
  double? _feedMinValue;
  double? _feedMaxValue;
  String? _feedSearch;

  /// Incremented on every fetch; responses from older generations are
  /// discarded so fast filter changes cannot resurrect stale results.
  int _feedGeneration = 0;

  var selectedCity = 'Meknès'.obs;
  var selectedCityId = Rxn<int>(); // resolved from auth seed, then GET /cities
  var selectedCategory = ''.obs;
  var selectedGenderFilter = ''.obs;
  var selectedSizeFilter = ''.obs;
  var campusOnlyFilter = false.obs;
  var recent24hOnlyFilter = false.obs;

  List<ListingModel> get visibleFeedListings {
    final gFilter = selectedGenderFilter.value.trim().toLowerCase();
    final sFilter = selectedSizeFilter.value.trim().toUpperCase();
    final campusOnly = campusOnlyFilter.value;

    if (gFilter.isEmpty && sFilter.isEmpty && !campusOnly) {
      return listings;
    }

    return listings.where((item) {
      if (gFilter.isNotEmpty) {
        final itemG = item.gender ?? '';
        final titleLow = item.title.toLowerCase();
        final matchesG = itemG == gFilter ||
            itemG == 'unisexe' ||
            (itemG.isEmpty && titleLow.contains(gFilter));
        if (!matchesG) return false;
      }
      if (sFilter.isNotEmpty) {
        final itemS = item.size ?? '';
        if (itemS != sFilter) return false;
      }
      if (campusOnly) {
        final hasCampus = (item.campus != null && item.campus!.isNotEmpty) ||
            (item.neighborhood != null &&
                RegExp(r'ensam|umi|usmba|um5|uh2|uca|encg|ensa|fst|campus|fac',
                        caseSensitive: false)
                    .hasMatch(item.neighborhood!));
        if (!hasCampus) return false;
      }
      return true;
    }).toList();
  }

  void clearSubFilters() {
    selectedGenderFilter.value = '';
    selectedSizeFilter.value = '';
    campusOnlyFilter.value = false;
    recent24hOnlyFilter.value = false;
  }
  var categories = <String>[].obs;
  var conditions = <String>[].obs;
  var cities = <CityModel>[].obs;
  var errorMessage = ''.obs;
  final isShowingCachedFeed = false.obs;

  String get _cacheUserId {
    if (Get.isRegistered<AuthController>()) {
      final uid = Get.find<AuthController>().userId.value.trim();
      if (uid.isNotEmpty) return uid;
    }
    return 'guest';
  }

  /// Offline feed cache is namespaced by user + city so it never leaks
  /// across accounts or bleeds one city's feed into another.
  String _feedCacheKey({int? cityId, bool allCities = false}) =>
      'trocly_cached_feed_v1_${_cacheUserId}_${allCities ? 'all' : (cityId?.toString() ?? 'unresolved')}';

  /// Removes every offline feed cache entry (all users/cities + legacy key).
  Future<void> clearFeedCaches() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys()) {
        if (key == 'trocly_cached_feed' ||
            key.startsWith('trocly_cached_feed_')) {
          await prefs.remove(key);
        }
      }
    } catch (_) {}
  }

  static String _normalizeCityName(String name) {
    const accents = {
      'à': 'a', 'â': 'a', 'ä': 'a',
      'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
      'î': 'i', 'ï': 'i',
      'ô': 'o', 'ö': 'o',
      'ù': 'u', 'û': 'u', 'ü': 'u',
      'ç': 'c',
    };
    return name
        .trim()
        .toLowerCase()
        .split('')
        .map((ch) => accents[ch] ?? ch)
        .join();
  }

  /// Resolves a city name to its server id (live catalog first, then the
  /// static auth map) with accent-insensitive matching. Null when unknown.
  int? _resolveCityId(String name) {
    final exact = cities.firstWhereOrNull((c) => c.name == name);
    if (exact != null) return exact.id;
    final normalized = _normalizeCityName(name);
    final byCatalog = cities
        .firstWhereOrNull((c) => _normalizeCityName(c.name) == normalized);
    if (byCatalog != null) return byCatalog.id;
    for (final entry in AuthController.cityIdMap.entries) {
      if (_normalizeCityName(entry.key) == normalized) return entry.value;
    }
    return null;
  }

  /// Seeds the feed city from the authenticated user's saved city (auth
  /// default for guests) instead of hard-coding Meknès / id 1.
  void _seedCityFromAuth() {
    if (!Get.isRegistered<AuthController>()) return;
    final authCity = Get.find<AuthController>().selectedCity.value.trim();
    if (authCity.isNotEmpty) {
      selectedCity.value = authCity;
      selectedCityId.value = _resolveCityId(authCity) ??
          AuthController.cityIdMap[authCity];
    }
  }



  @override
  void onInit() {
    super.onInit();
    _seedCityFromAuth();
    _restoreCachedFeed();
    fetchCategories();
    fetchConditions();
    _bootstrapFeed();
  }

  Future<void> _bootstrapFeed() async {
    await fetchCities();
    await fetchListings();
  }

  /// Upload une photo sélectionnée sur le backend
  Future<String?> uploadImage(XFile file) async {
    try {
      final bytes = await file.readAsBytes();
      final name = file.name.isNotEmpty ? file.name : 'photo.jpg';

      // Détecter le MediaType approprié
      MediaType contentType = MediaType('image', 'jpeg');
      if (name.toLowerCase().endsWith('.png')) {
        contentType = MediaType('image', 'png');
      } else if (name.toLowerCase().endsWith('.webp')) {
        contentType = MediaType('image', 'webp');
      }

      final response = await TroclyHttp.postMultipart(
        '/upload/image',
        bytes: bytes,
        filename: name,
        contentType: contentType,
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = TroclyHttp.tryDecodeJson(response.body);
        Object? relativeUrl;
        if (data is Map && data['data'] is Map) {
          relativeUrl = (data['data'] as Map)['url'];
        }
        if (relativeUrl != null) {
          return relativeUrl.toString();
        }
        errorMessage.value = ArabicContentHelper.msg(
          'Réponse du serveur illisible.',
          'رد غير صالح من الخادم.',
        );
      } else {
        debugPrint('Upload failed with status: ${response.statusCode}, body: ${response.body}');
        final readable = TroclyHttp.errorMessageFromResponse(
              response,
              fallback: ArabicContentHelper.msg(
                'Erreur serveur (${response.statusCode})',
                'خطأ في الخادم (${response.statusCode})',
              ),
            ) ??
            '';
        errorMessage.value = readable;
        Get.snackbar(
          ArabicContentHelper.isArabic ? 'تم رفض الصورة' : 'Image refusée (Modération IA)',
          readable,
          backgroundColor: Colors.red.shade700,
          colorText: Colors.white,
          duration: const Duration(seconds: 5),
        );
      }
    } catch (e) {
      debugPrint('Error uploadImage: $e');
      errorMessage.value = TroclyHttp.networkErrorMessage();
    }
    return null;
  }

  /// Récupération dynamique des villes (Story B5)
  Future<void> fetchCities() async {
    try {
      final response = await TroclyHttp.get('/cities');
      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body);
        cities.value = data.map((c) => CityModel.fromJson(c)).toList();
        if (cities.isNotEmpty) {
          // Resolve the selected city (seeded from auth) against the server
          // catalog. If unknown, keep the name and leave the id unresolved
          // rather than silently switching to a different city.
          final resolvedId = _resolveCityId(selectedCity.value);
          if (resolvedId != null) {
            selectedCityId.value = resolvedId;
          }
        }
      }
    } catch (e) {
      debugPrint('Error fetching cities: $e');
    }
  }

  /// Récupération des catégories
  Future<void> fetchCategories() async {
    try {
      final response = await TroclyHttp.get('/listings/meta/categories');
      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body);
        categories.value = List<String>.from(data);
      }
    } catch (e) {
      debugPrint('Error fetching categories: $e');
    }
  }

  /// Récupération des conditions
  Future<void> fetchConditions() async {
    try {
      final response = await TroclyHttp.get('/listings/meta/conditions');
      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body);
        conditions.value = List<String>.from(data);
      }
    } catch (e) {
      debugPrint('Error fetching conditions: $e');
    }
  }

  /// Story A1 / B4 - Récupération filtrée du feed
  ///
  /// Page 1 establishes the centralized query state; later pages reuse it.
  /// A generation counter discards stale responses when filters change
  /// mid-flight. The JWT is sent when available (optional auth) so the API
  /// excludes blocked users server-side; pagination uses the API `total`
  /// instead of the locally filtered page length.
  Future<void> fetchListings({
    int? cityId,
    bool allCities = false,
    String? category,
    String? condition,
    double? minValue,
    double? maxValue,
    String? search,
    int page = 1,
    int limit = 20,
  }) async {
    final generation = ++_feedGeneration;
    isLoading.value = true;
    errorMessage.value = '';

    try {
      final int? effectiveCityId;
      final String? effectiveCategory;
      final String? effectiveCondition;
      final double? effectiveMinValue;
      final double? effectiveMaxValue;
      final String? effectiveSearch;

      if (page == 1) {
        effectiveCityId =
            allCities ? null : (cityId ?? selectedCityId.value);
        final rawCategory = category ??
            (selectedCategory.value.isNotEmpty
                ? selectedCategory.value
                : null);
        effectiveCategory = (rawCategory == null ||
                rawCategory.isEmpty ||
                rawCategory == 'Tous')
            ? null
            : rawCategory;
        effectiveCondition =
            (condition != null && condition.isNotEmpty) ? condition : null;
        effectiveMinValue = minValue;
        effectiveMaxValue = maxValue;
        effectiveSearch =
            (search != null && search.isNotEmpty) ? search : null;

        _feedCityId = effectiveCityId;
        _feedCategory = effectiveCategory;
        _feedCondition = effectiveCondition;
        _feedMinValue = effectiveMinValue;
        _feedMaxValue = effectiveMaxValue;
        _feedSearch = effectiveSearch;
      } else {
        effectiveCityId = _feedCityId;
        effectiveCategory = _feedCategory;
        effectiveCondition = _feedCondition;
        effectiveMinValue = _feedMinValue;
        effectiveMaxValue = _feedMaxValue;
        effectiveSearch = _feedSearch;
      }

      final queryParams = <String, String>{
        'page': page.toString(),
        'limit': limit.toString(),
        if (effectiveCityId != null) 'cityId': effectiveCityId.toString(),
        if (effectiveCategory != null) 'category': effectiveCategory,
        if (effectiveCondition != null) 'condition': effectiveCondition,
        if (effectiveMinValue != null)
          'minValue': effectiveMinValue.toString(),
        if (effectiveMaxValue != null)
          'maxValue': effectiveMaxValue.toString(),
        if (effectiveSearch != null) 'search': effectiveSearch,
      };

      final response =
          await TroclyHttp.get('/listings', queryParameters: queryParams);

      // A newer request superseded this one: discard stale results.
      if (generation != _feedGeneration) return;

      if (response.statusCode == 200) {
        final data = TroclyHttp.tryDecodeJson(response.body);
        final listingsData =
            data is Map && data['listings'] is List
                ? data['listings'] as List
                : <dynamic>[];
        final totalRaw = data is Map ? data['total'] : null;
        final total =
            totalRaw is int ? totalRaw : int.tryParse(totalRaw?.toString() ?? '');
        final parsed = listingsData
            .whereType<Map>()
            .map((l) => ListingModel.fromJson(Map<String, dynamic>.from(l)))
            .where((l) => !blockedUserIds.contains(l.userId))
            .toList();
        if (page == 1) {
          listings.value = parsed;
          isShowingCachedFeed.value = false;
          if (effectiveSearch == null &&
              effectiveCondition == null &&
              effectiveCategory == null &&
              effectiveMinValue == null &&
              effectiveMaxValue == null) {
            try {
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString(
                _feedCacheKey(
                    cityId: effectiveCityId,
                    allCities: effectiveCityId == null),
                jsonEncode(listingsData.take(20).toList()),
              );
            } catch (_) {}
          }
        } else {
          final existingIds = listings.map((e) => e.id).toSet();
          listings.addAll(parsed.where((p) => !existingIds.contains(p.id)));
        }
        currentPage.value = page;
        if (total != null) {
          totalListings.value = total;
          hasMore.value = page * limit < total;
        } else {
          hasMore.value = listingsData.length >= limit;
        }
      } else {
        errorMessage.value = TroclyHttp.errorMessageFromResponse(
              response,
              fallback: ArabicContentHelper.msg(
                'Échec du chargement des annonces',
                'تعذّر تحميل الإعلانات',
              ),
            ) ??
            '';
      }
    } catch (e) {
      if (generation != _feedGeneration) return;
      errorMessage.value = TroclyHttp.networkErrorMessage();
      if (page == 1 && listings.isEmpty) {
        await _restoreCachedFeed();
      }
    } finally {
      if (generation == _feedGeneration) {
        isLoading.value = false;
      }
    }
  }

  final blockedUserIds = <String>{}.obs;
  final blockedUsers = <Map<String, dynamic>>[].obs;

  Future<void> _restoreCachedFeed() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final allCities = selectedCity.value == 'Toutes les villes' ||
          selectedCity.value == 'كل المدن';
      final raw = prefs.getString(
        _feedCacheKey(cityId: selectedCityId.value, allCities: allCities),
      );
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final restored = decoded
              .whereType<Map>()
              .map((e) => ListingModel.fromJson(Map<String, dynamic>.from(e)))
              .where((l) => !blockedUserIds.contains(l.userId))
              .toList();
          if (restored.isNotEmpty) {
            listings.value = restored;
            isShowingCachedFeed.value = true;
          }
        }
      }
    } catch (_) {}
  }

  Future<Map<String, dynamic>?> aiSuggestFromTitle(
    String title, {
    String? category,
  }) async {
    try {
      final resp = await TroclyHttp.post(
        '/listings/ai-suggest',
        body: jsonEncode({
          'title': title.trim(),
          if (category != null && category.isNotEmpty) 'category': category,
        }),
      );
      if (resp.statusCode == 200 || resp.statusCode == 201) {
        return Map<String, dynamic>.from(jsonDecode(resp.body));
      }
    } catch (e) {
      debugPrint('aiSuggestFromTitle error: $e');
    }
    return null;
  }

  Future<List<ListingModel>> fetchSimilarListings(String listingId) async {
    try {
      final resp = await TroclyHttp.get(
        '/listings/${Uri.encodeComponent(listingId)}/similar?limit=6',
      );
      if (resp.statusCode == 200) {
        final List data = jsonDecode(resp.body);
        return data
            .whereType<Map>()
            .map((e) => ListingModel.fromJson(Map<String, dynamic>.from(e)))
            .where((l) => !blockedUserIds.contains(l.userId))
            .toList();
      }
    } catch (e) {
      debugPrint('fetchSimilarListings error: $e');
    }
    return const [];
  }

  Future<void> fetchBlockedUsers() async {
    final auth = Get.find<AuthController>();
    if (auth.authToken.value.isEmpty) {
      blockedUserIds.clear();
      blockedUsers.clear();
      return;
    }
    try {
      final resp = await TroclyHttp.get(
        '/users/me/blocked',
      );
      if (resp.statusCode == 200) {
        final List data = jsonDecode(resp.body);
        final list = data
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        blockedUsers.value = list;
        blockedUserIds.assignAll(
          list.map((e) => (e['id'] ?? '').toString()).where((id) => id.isNotEmpty),
        );
        listings.removeWhere((l) => blockedUserIds.contains(l.userId));
      }
    } catch (e) {
      debugPrint('fetchBlockedUsers error: $e');
    }
  }

  Future<bool> blockUser(String targetUserId, {String? displayName}) async {
    try {
      final resp = await TroclyHttp.post(
        '/users/${Uri.encodeComponent(targetUserId)}/block',
      );
      if (resp.statusCode == 200 || resp.statusCode == 201) {
        blockedUserIds.add(targetUserId);
        listings.removeWhere((l) => l.userId == targetUserId);
        await fetchBlockedUsers();
        return true;
      }
    } catch (e) {
      debugPrint('blockUser error: $e');
    }
    return false;
  }

  Future<bool> unblockUser(String targetUserId) async {
    try {
      final resp = await TroclyHttp.delete(
        '/users/${Uri.encodeComponent(targetUserId)}/block',
      );
      if (resp.statusCode == 200 || resp.statusCode == 204) {
        blockedUserIds.remove(targetUserId);
        blockedUsers.removeWhere((u) => u['id']?.toString() == targetUserId);
        return true;
      }
    } catch (e) {
      debugPrint('unblockUser error: $e');
    }
    return false;
  }

  /// Phase 3.2 - Pagination infinie
  Future<void> fetchMoreListings() async {
    if (isLoading.value || isLoadingMore.value || !hasMore.value) return;
    isLoadingMore.value = true;
    try {
      await fetchListings(page: currentPage.value + 1, limit: 20);
    } finally {
      isLoadingMore.value = false;
    }
  }

  /// Phase 2.1 - Smart Matching (« Double Coïncidence des Besoins »)
  Future<void> fetchSmartMatches() async {
    final auth = Get.find<AuthController>();
    if (auth.authToken.value.isEmpty) {
      smartMatches.clear();
      return;
    }
    try {
      final resp = await TroclyHttp.get(
        '/listings/matches?limit=8',
      );
      if (resp.statusCode == 200) {
        final List data = jsonDecode(resp.body);
        smartMatches.value = data.map((e) => ListingModel.fromJson(e)).toList();
      }
    } catch (e) {
      debugPrint('fetchSmartMatches warning: $e');
    }
  }

  /// Story B5 - Changer de ville
  void changeCity(String cityName) {
    if (cityName == 'Toutes les villes' ||
        cityName == 'كل المدن' ||
        cityName == 'all') {
      selectedCity.value = 'Toutes les villes';
      selectedCityId.value = null;
      fetchListings(allCities: true);
      return;
    }
    selectedCity.value = cityName;
    selectedCityId.value = _resolveCityId(cityName);
    fetchListings(cityId: selectedCityId.value);
  }

  void filterByCity(String cityName) => changeCity(cityName);

  /// Filtrer par catégorie
  void filterByCategory(String cat) {
    selectedCategory.value = cat;
    fetchListings(
      cityId: selectedCityId.value,
      category: (cat.isEmpty || cat == 'Tous') ? null : cat,
    );
  }

  /// Recherche par mot clé
  Future<void> searchListings(String keyword) async {
    await fetchListings(
      cityId: selectedCityId.value,
      search: keyword.trim().isEmpty ? null : keyword.trim(),
    );
  }

  /// Story B1 & B2 - Publier une annonce
  Future<bool> createListing({
    required String title,
    required String description,
    required String category,
    required String condition,
    required double estimatedValue,
    required int cityId,
    List<String> photos = const [],
    Map<String, dynamic> attributes = const {},
  }) async {
    isLoading.value = true;

    try {
      final response = await TroclyHttp.post(
        '/listings',
        body: jsonEncode({
          'title': title,
          'description': description,
          'category': category,
          'condition': condition,
          'estimatedValue': estimatedValue,
          'cityId': cityId,
          'photos': photos,
          'attributes': attributes,
        }),
      );

      if (response.statusCode == 201 || response.statusCode == 200) {
        errorMessage.value = '';
        await fetchListings();
        await fetchMyListings(status: 'active');
        return true;
      } else if (response.statusCode == 409) {
        final err = jsonDecode(response.body);
        errorMessage.value = TroclyHttp.extractErrorMessage(err) ??
            ArabicContentHelper.msg(
              'Annonce similaire détectée : vous possédez déjà une annonce active identique.',
              'تم اكتشاف إعلان مشابه: لديك إعلان نشط مطابق بالفعل.',
            );
        return false;
      } else {
        String readable = ArabicContentHelper.isArabic
            ? 'تعذّر نشر الإعلان'
            : 'Impossible de publier l\'annonce';
        try {
          final err = jsonDecode(response.body);
          if (err is Map) {
            final isAr = ArabicContentHelper.isArabic;
            readable = (isAr && err['messageAr'] != null && err['messageAr'].toString().isNotEmpty)
                ? err['messageAr'].toString()
                : (TroclyHttp.extractErrorMessage(err) ?? readable);
          }
        } catch (_) {}
        errorMessage.value = readable;
        Get.snackbar(
          ArabicContentHelper.isArabic ? 'تم حظر الإعلان' : 'Publication bloquée',
          errorMessage.value,
          backgroundColor: Colors.red.shade700,
          colorText: Colors.white,
          duration: const Duration(seconds: 5),
        );
        return false;
      }
    } catch (e) {
      Get.snackbar(
        ArabicContentHelper.msg('Erreur réseau', 'خطأ في الشبكة'),
        TroclyHttp.networkErrorMessage(),
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  /// Story B3 - Récupérer mes propres annonces avec filtre de statut
  Future<void> fetchMyListings({String? status}) async {
    isMyListingsLoading.value = true;
    try {
      final response = await TroclyHttp.get(
        '/listings/user/my-listings',
        queryParameters: {
          if (status != null && status.isNotEmpty) 'status': status,
        },
      );
      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body);
        myListings.value = data.map((l) => ListingModel.fromJson(l)).toList();
      } else {
        myListings.clear();
      }
    } catch (e) {
      debugPrint('Error fetchMyListings: $e');
    } finally {
      isMyListingsLoading.value = false;
    }
  }

  /// Story B3 - Changer le statut d'une annonce (archiver / réactiver)
  Future<bool> changeListingStatus(String listingId, String newStatus) async {
    try {
      final response = await TroclyHttp.patch(
        '/listings/${Uri.encodeComponent(listingId)}/status',
        body: jsonEncode({'status': newStatus}),
      );

      if (response.statusCode == 200) {
        Get.snackbar(
          ArabicContentHelper.msg('Succès', 'تم بنجاح'),
          ArabicContentHelper.msg(
            'Statut de l\'annonce mis à jour ($newStatus)',
            'تم تحديث حالة الإعلان ($newStatus)',
          ),
        );
        await fetchMyListings();
        await fetchListings();
        return true;
      } else {
        final err = jsonDecode(response.body);
        Get.snackbar(
          'error'.tr,
          TroclyHttp.extractErrorMessage(err) ??
              ArabicContentHelper.msg('Action impossible', 'تعذر تنفيذ العملية'),
        );
        return false;
      }
    } catch (e) {
      Get.snackbar(
        ArabicContentHelper.msg('Erreur réseau', 'خطأ في الشبكة'),
        TroclyHttp.networkErrorMessage(),
      );
      return false;
    }
  }

  /// Story B3 - Modifier une annonce (titre, description, photos, catégorie, état, ville, souhaits)
  Future<bool> updateListing({
    required String listingId,
    required String title,
    required String description,
    required String category,
    required String condition,
    required String city,
    required List<String> photos,
    required Map<String, dynamic> attributes,
    required List<String> wishes,
  }) async {
    isLoading.value = true;
    errorMessage.value = '';
    try {
      final int cityId = _resolveCityId(city) ??
          AuthController.cityIdMap[city] ??
          selectedCityId.value ??
          1;

      final combinedAttributes = Map<String, dynamic>.from(attributes);
      if (wishes.isNotEmpty) {
        combinedAttributes['wishes'] = wishes;
      }

      final response = await TroclyHttp.patch(
        '/listings/${Uri.encodeComponent(listingId)}',
        body: jsonEncode({
          'title': title,
          'description': description,
          'category': category,
          'condition': condition,
          'cityId': cityId,
          'photos': photos,
          'attributes': combinedAttributes,
        }),
      );

      if (response.statusCode == 200) {
        await fetchListings();
        await fetchMyListings();
        return true;
      } else {
        final err = jsonDecode(response.body);
        errorMessage.value = TroclyHttp.extractErrorMessage(err) ??
            ArabicContentHelper.msg(
              'Modification impossible',
              'تعذر التعديل',
            );
        Get.snackbar('error'.tr, errorMessage.value);
        return false;
      }
    } catch (e) {
      errorMessage.value = TroclyHttp.networkErrorMessage();
      Get.snackbar(
        ArabicContentHelper.msg('Erreur réseau', 'خطأ في الشبكة'),
        TroclyHttp.networkErrorMessage(),
      );
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  /// Récupérer une annonce par son ID (deep link / retour après connexion)
  Future<ListingModel?> fetchListingById(String listingId) async {
    try {
      final response = await TroclyHttp.get(
        '/listings/${Uri.encodeComponent(listingId)}',
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is Map<String, dynamic>) {
          return ListingModel.fromJson(data);
        }
      }
    } catch (e) {
      debugPrint('Error fetchListingById: $e');
    }
    return null;
  }

  /// AI Photo Autofill (Gemini Vision): returns suggested title/category/condition/description or null
  Future<Map<String, dynamic>?> aiAutofillFromPhoto(
    List<int> bytes, {
    String mimeType = 'image/jpeg',
  }) async {
    errorMessage.value = '';
    try {
      final resp = await TroclyHttp.post(
        '/listings/ai-autofill',
        body: jsonEncode({
          'imageBase64': base64Encode(bytes),
          'mimeType': mimeType,
        }),
      );
      final data = resp.body.isNotEmpty ? jsonDecode(resp.body) : {};
      if (resp.statusCode == 200 || resp.statusCode == 201) {
        return Map<String, dynamic>.from(data);
      }
      final isAr = ArabicContentHelper.isArabic;
      errorMessage.value = (isAr && data['messageAr'] != null)
          ? data['messageAr'].toString()
          : (TroclyHttp.extractErrorMessage(data) ?? 'Analyse IA impossible');
    } catch (e) {
      errorMessage.value = ArabicContentHelper.msg('Erreur réseau. Vérifiez votre connexion Internet.', 'خطأ في الشبكة. تحقق من اتصالك بالإنترنت.');
    }
    return null;
  }

  /// Story B3 - Supprimer une annonce
  Future<bool> deleteListing(String listingId) async {
    try {
      final response = await TroclyHttp.delete(
        '/listings/${Uri.encodeComponent(listingId)}',
      );

      if (response.statusCode == 200) {
        Get.snackbar(
          ArabicContentHelper.msg('Succès', 'تم بنجاح'),
          ArabicContentHelper.msg(
            'Annonce supprimée avec succès',
            'تم حذف الإعلان بنجاح',
          ),
        );
        await fetchMyListings();
        await fetchListings();
        return true;
      } else {
        final err = jsonDecode(response.body);
        Get.snackbar(
          'error'.tr,
          TroclyHttp.extractErrorMessage(err) ??
              ArabicContentHelper.msg('Suppression impossible', 'تعذر الحذف'),
        );
        return false;
      }
    } catch (e) {
      Get.snackbar(
        ArabicContentHelper.msg('Erreur réseau', 'خطأ في الشبكة'),
        TroclyHttp.networkErrorMessage(),
      );
      return false;
    }
  }

  /// Méthode helper appelée depuis create_listing_screen.dart
  Future<bool> publishListingEnhanced({
    required String title,
    required String description,
    required String category,
    required String condition,
    required double estimatedValue,
    required String city,
    required List<String> photos,
    required Map<String, dynamic> attributes,
    required List<String> wishes,
  }) async {
    final int cityId = _resolveCityId(city) ??
        AuthController.cityIdMap[city] ??
        selectedCityId.value ??
        1;

    final combinedAttributes = Map<String, dynamic>.from(attributes);
    if (wishes.isNotEmpty) {
      combinedAttributes['wishes'] = wishes;
    }

    return await createListing(
      title: title,
      description: description,
      category: category,
      condition: condition,
      estimatedValue: estimatedValue,
      cityId: cityId,
      photos: photos,
      attributes: combinedAttributes,
    );
  }
}
