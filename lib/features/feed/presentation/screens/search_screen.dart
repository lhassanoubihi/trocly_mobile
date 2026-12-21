import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../controllers/auth_controller.dart';
import '../../../../controllers/listings_controller.dart';
import '../../../../controllers/wishlist_controller.dart';
import '../../../../core/i18n/app_translations.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/haptics.dart';
import '../../../../core/widgets/in_app_toast.dart';
import '../../../../core/widgets/listing_card.dart';
import '../../../../core/widgets/state_page.dart';
import '../../../../core/widgets/trocly_bottom_nav.dart';
import '../../../../core/widgets/trocly_brand_header.dart';
import '../../../../core/widgets/trocly_image.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({Key? key}) : super(key: key);

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final ListingsController _listingsController = Get.find<ListingsController>();
  final _searchController = TextEditingController();

  String? _selectedCategory;
  String? _selectedCondition;
  String? _selectedCity;
  bool _mapMode = false;
  List<String> _recentSearches = [];

  static const List<String> _popularSuggestions = [
    'iPhone',
    'Vélo',
    'PS5',
    'Montre',
    'Livres',
    'Appareil photo',
  ];

  static const Map<String, LatLng> _cityCoords = {
    'Meknès': LatLng(33.8935, -5.5473),
    'Fès': LatLng(34.0331, -5.0003),
    'Rabat': LatLng(34.0209, -6.8416),
    'Casablanca': LatLng(33.5731, -7.5898),
    'Marrakech': LatLng(31.6295, -7.9811),
    'Tanger': LatLng(35.7595, -5.8340),
    'Agadir': LatLng(30.4278, -9.5981),
    'Oujda': LatLng(34.6814, -1.9086),
    'Kénitra': LatLng(34.2610, -6.5802),
    'Tétouan': LatLng(35.5785, -5.3684),
  };

  final List<String> _categories = const [
    'Tous',
    'Vêtements',
    'Électronique',
    'Maison',
    'Véhicules',
    'Sport',
    'Livres',
    'Bricolage',
  ];

  final Map<String, String> _conditionLabels = const {
    'neuf': 'Neuf',
    'comme_neuf': 'Comme neuf',
    'tres_bon': 'Très bon état',
    'bon': 'Bon état',
    'use': 'Usé',
  };

  @override
  void initState() {
    super.initState();
    _selectedCity = _listingsController.selectedCity.value;
    _loadRecentSearches();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_listingsController.cities.isEmpty) {
        _listingsController.fetchCities();
      }
    });
  }

  /// Recent searches are namespaced per account (guest while signed out)
  /// and purged with the other user caches on logout.
  String get _recentSearchesKey {
    var uid = 'guest';
    if (Get.isRegistered<AuthController>()) {
      final id = Get.find<AuthController>().userId.value.trim();
      if (id.isNotEmpty) uid = id;
    }
    return 'recent_searches_v1_$uid';
  }

  Future<void> _loadRecentSearches() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_recentSearchesKey) ?? const [];
      if (mounted) setState(() => _recentSearches = list);
    } catch (_) {}
  }

  Future<void> _saveRecentSearch(String term) async {
    final clean = term.trim();
    if (clean.isEmpty) return;
    final updated = [clean, ..._recentSearches.where((e) => e != clean)]
        .take(6)
        .toList();
    setState(() => _recentSearches = updated);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_recentSearchesKey, updated);
    } catch (_) {}
  }

  Future<void> _saveSearchAsWishlistAlert() async {
    final q = _searchController.text.trim();
    if (q.isEmpty) return;
    TroclyHaptics.medium();
    final wishCtrl = Get.isRegistered<WishlistController>()
        ? Get.find<WishlistController>()
        : Get.put(WishlistController());
    final ok = await wishCtrl.addWishlist(
      title: q,
      category: (_selectedCategory != null && _selectedCategory != 'Tous')
          ? _selectedCategory
          : null,
    );
    if (!mounted) return;
    if (ok) {
      final isAr = ArabicContentHelper.isArabic;
      InAppToast.show(
        title: isAr ? 'تم إنشاء تنبيه الرغبات' : 'Alerte wishlist créée',
        body: isAr
            ? 'سيتم إشعارك فور نشر "$q".'
            : 'Vous serez prévenu dès qu\'un "$q" est publié.',
      );
    }
  }

  void _applyFilters() {
    final q = _searchController.text.trim();
    if (q.isNotEmpty) {
      _saveRecentSearch(q);
    }
    final allCities = _selectedCity == 'Toutes';
    int? cityId;
    if (!allCities && _selectedCity != null) {
      final found = _listingsController.cities.firstWhereOrNull((c) => c.name == _selectedCity);
      if (found != null) cityId = found.id;
    }

    _listingsController.fetchListings(
      search: _searchController.text.trim().isEmpty ? null : _searchController.text.trim(),
      category: (_selectedCategory == null || _selectedCategory == 'Tous') ? null : _selectedCategory,
      condition: _selectedCondition,
      cityId: cityId,
      allCities: allCities,
    );
  }

  void _reset() {
    setState(() {
      _searchController.clear();
      _selectedCategory = null;
      _selectedCondition = null;
      _selectedCity = _listingsController.selectedCity.value;
    });
    _listingsController.fetchListings();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgOf(context),
      bottomNavigationBar: const TroclyBottomNav(currentIndex: 1),
      appBar: AppBar(
        title: TroclyAppBarTitle(pageTitle: 'nav_explore'.tr),
        actions: [
          IconButton(
            tooltip: ArabicContentHelper.isArabic
                ? 'مساعد تروكلي الصوتي (Gemini)'
                : 'Assistant IA Vocal (Darija / AR / FR)',
            icon: const Icon(
              Icons.auto_awesome_rounded,
              color: AppColors.accent,
            ),
            onPressed: () => Get.toNamed('/ai-assistant'),
          ),
          IconButton(
            tooltip: _mapMode
                ? (ArabicContentHelper.isArabic ? 'عرض القائمة' : 'Vue Liste')
                : (ArabicContentHelper.isArabic ? 'خريطة تفاعلية' : 'Vue Carte'),
            icon: Icon(
              _mapMode ? Icons.grid_view_rounded : Icons.map_outlined,
              color: AppColors.accent,
            ),
            onPressed: () => setState(() => _mapMode = !_mapMode),
          ),
          TextButton(
            onPressed: _reset,
            child: Text(
              'reset'.tr,
              style: AppTypography.sans(size: 12.5, color: AppColors.accent, weight: FontWeight.w600),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
            child: Column(
              children: [
                TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _applyFilters(),
                  decoration: InputDecoration(
                    hintText: 'search_full_hint'.tr,
                    prefixIcon: const Icon(Icons.search_rounded, size: 20, color: AppColors.textSecondary),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.arrow_forward_rounded, size: 19, color: AppColors.accent),
                      onPressed: _applyFilters,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(26),
                      borderSide: const BorderSide(color: AppColors.line),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(26),
                      borderSide: const BorderSide(color: AppColors.line),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(26),
                      borderSide: const BorderSide(color: AppColors.accent, width: 1.5),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 32,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          avatar: const Icon(
                            Icons.mic_rounded,
                            size: 15,
                            color: Colors.white,
                          ),
                          label: Text(
                            ArabicContentHelper.isArabic
                                ? 'اسأل بصوتك (دارجة / عربي / FR)'
                                : 'Parler à l’IA (Darija / AR / FR)',
                            style: AppTypography.sans(
                              size: 11.5,
                              weight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                          backgroundColor: AppColors.accent,
                          side: BorderSide.none,
                          onPressed: () => Get.toNamed('/ai-assistant'),
                        ),
                      ),
                      if (_searchController.text.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ActionChip(
                            avatar: const Icon(
                              Icons.notifications_active_outlined,
                              size: 15,
                              color: AppColors.accent,
                            ),
                            label: Text(
                              ArabicContentHelper.isArabic
                                  ? 'تنبيه "${_searchController.text.trim()}"'
                                  : 'Alerte "${_searchController.text.trim()}"',
                              style: AppTypography.sans(
                                size: 11.5,
                                weight: FontWeight.w600,
                                color: AppColors.accent,
                              ),
                            ),
                            backgroundColor: AppColors.accentLight,
                            side: BorderSide.none,
                            onPressed: _saveSearchAsWishlistAlert,
                          ),
                        ),
                      ...(_recentSearches.isNotEmpty
                              ? _recentSearches
                              : _popularSuggestions)
                          .map((term) => Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ActionChip(
                                  avatar: Icon(
                                    _recentSearches.isNotEmpty
                                        ? Icons.history_rounded
                                        : Icons.trending_up_rounded,
                                    size: 14,
                                    color: AppColors.subTextOf(context),
                                  ),
                                  label: Text(
                                    term,
                                    style: AppTypography.sans(
                                      size: 11.5,
                                      color: AppColors.inkOf(context),
                                    ),
                                  ),
                                  backgroundColor: AppColors.surfaceOf(context),
                                  side: BorderSide(color: AppColors.lineOf(context)),
                                  onPressed: () {
                                    TroclyHaptics.selection();
                                    _searchController.text = term;
                                    _applyFilters();
                                  },
                                ),
                              )),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 36,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      // Ville
                      Obx(() {
                        final cities = _listingsController.cities;
                        final cityNames = ['Toutes', ...cities.map((c) => c.name)];
                        final currentVal =
                            cityNames.contains(_selectedCity) ? _selectedCity : null;
                        return _filterDropdown<String>(
                          value: currentVal,
                          hint: 'filter_city'.tr,
                          items: cityNames
                              .map((name) => DropdownMenuItem(
                                    value: name,
                                    child: Text(ArabicContentHelper.translateCity(name)),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            setState(() => _selectedCity = v);
                            if (v != null && v != 'Toutes') {
                              _listingsController.changeCity(v);
                            }
                            _applyFilters();
                          },
                        );
                      }),
                      const SizedBox(width: 8),
                      // Catégorie
                      _filterDropdown<String>(
                        value: _selectedCategory,
                        hint: 'filter_category'.tr,
                        items: _categories
                            .map((c) => DropdownMenuItem(
                                  value: c,
                                  child: Text(ArabicContentHelper.translateCategory(c)),
                                ))
                            .toList(),
                        onChanged: (v) {
                          setState(() => _selectedCategory = v);
                          _applyFilters();
                        },
                      ),
                      const SizedBox(width: 8),
                      // État
                      _filterDropdown<String>(
                        value: _selectedCondition,
                        hint: 'filter_condition'.tr,
                        items: _conditionLabels.entries
                            .map((e) => DropdownMenuItem(
                                  value: e.key,
                                  child: Text(ArabicContentHelper.translateCondition(e.key)),
                                ))
                            .toList(),
                        onChanged: (v) {
                          setState(() => _selectedCondition = v);
                          _applyFilters();
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Obx(() {
              if (_listingsController.isLoading.value) {
                return const Center(
                  child: CircularProgressIndicator(color: AppColors.accent, strokeWidth: 2.5),
                );
              }
              if (_listingsController.listings.isEmpty) {
                return StatePage(
                  type: StatePageType.emptyResults,
                  actionLabel: 'reset'.tr,
                  onAction: _reset,
                );
              }
              if (_mapMode) {
                return _buildInteractiveMap(_listingsController.listings);
              }
              return GridView.builder(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  childAspectRatio: 0.68,
                  crossAxisSpacing: 14,
                  mainAxisSpacing: 20,
                ),
                itemCount: _listingsController.listings.length,
                itemBuilder: (_, index) {
                  final item = _listingsController.listings[index];
                  return ListingCard(
                    id: item.id,
                    title: item.title,
                    condition: item.condition,
                    cityName: item.city,
                    photoUrl: item.photos.isNotEmpty ? item.photos.first : null,
                    wishLabel: item.wishSummary,
                    heroSource: 'search',
                    onTap: () => Get.toNamed(
                      '/listing/${item.id}',
                      arguments: {
                        'listing': item,
                        'heroSource': 'search',
                      },
                    ),
                  );
                },
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildInteractiveMap(List<ListingModel> items) {
    final isAr = ArabicContentHelper.isArabic;
    final center = (_selectedCity != null && _cityCoords.containsKey(_selectedCity))
        ? _cityCoords[_selectedCity!]!
        : const LatLng(33.8935, -5.5473);

    final markers = <Marker>[];
    for (int i = 0; i < items.length && i < 40; i++) {
      final item = items[i];
      final base = _cityCoords[item.city] ?? const LatLng(33.8935, -5.5473);
      final LatLng point;
      if (item.lat != null && item.lng != null) {
        point = LatLng(item.lat!, item.lng!);
      } else {
        // Slight deterministic spiral offset so multiple listings in the same city stay clickable
        final latOff = ((i % 5) - 2) * 0.008;
        final lngOff = (((i ~/ 5) % 5) - 2) * 0.010;
        point = LatLng(base.latitude + latOff, base.longitude + lngOff);
      }
      markers.add(
        Marker(
          point: point,
          width: 44,
          height: 44,
          child: GestureDetector(
            onTap: () => _showMapListingSheet(item),
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.accent,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2.5),
                boxShadow: AppColors.coralShadow,
              ),
              child: const Icon(
                Icons.swap_horiz_rounded,
                color: Colors.white,
                size: 20,
              ),
            ),
          ),
        ),
      );
    }

    return Stack(
      children: [
        FlutterMap(
          options: MapOptions(
            initialCenter: center,
            initialZoom: _selectedCity != null && _selectedCity != 'Toutes' ? 11.5 : 6.2,
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.ensam.trocly',
            ),
            MarkerLayer(markers: markers),
          ],
        ),
        Positioned(
          top: 12,
          left: 16,
          right: 16,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: AppColors.surfaceOf(context).withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(18),
              boxShadow: AppColors.cardShadow,
            ),
            child: Row(
              children: [
                const Icon(Icons.location_on_rounded, size: 17, color: AppColors.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isAr
                        ? '${items.length} إعلان على الخريطة · اضغط على أي رمز'
                        : '${items.length} annonce(s) sur la carte · Appuyez sur un repère',
                    style: AppTypography.sans(size: 12, weight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _showMapListingSheet(ListingModel item) {
    final center = (_selectedCity != null && _cityCoords.containsKey(_selectedCity))
        ? _cityCoords[_selectedCity!]!
        : const LatLng(33.8935, -5.5473);
    final itemPt = (item.lat != null && item.lng != null)
        ? LatLng(item.lat!, item.lng!)
        : (_cityCoords[item.city] ?? center);
    final km = const Distance().as(LengthUnit.Kilometer, center, itemPt);
    final zoneLabel = item.neighborhood != null
        ? '${item.neighborhood}, ${item.localizedCity}'
        : item.localizedCity;

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.bgOf(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  width: 78,
                  height: 78,
                  color: AppColors.imagePlaceholder,
                  child: item.photos.isNotEmpty
                      ? TroclyImage(
                          url: item.photos.first,
                          fit: BoxFit.cover,
                        )
                      : const Icon(Icons.inventory_2_outlined,
                          color: AppColors.textSecondary),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.localizedTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.sans(size: 15, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${item.localizedCategory} · $zoneLabel${km > 0 ? ' · ~${km.toStringAsFixed(1)} km' : ''}',
                      style: AppTypography.sans(
                          size: 12, color: AppColors.subTextOf(context)),
                    ),
                    const SizedBox(height: 8),
                    ElevatedButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        Get.toNamed('/listing/${item.id}', arguments: item);
                      },
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                      ),
                      child: Text(
                        ArabicContentHelper.isArabic ? 'عرض الإعلان' : 'Voir l\'annonce',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _filterDropdown<T>({
    required T? value,
    required String hint,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    final active = value != null && value != 'Tous' && value != 'Toutes';
    return Builder(
      builder: (context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: active ? AppColors.accent : AppColors.surfaceOf(context),
          borderRadius: BorderRadius.circular(22),
          boxShadow: active ? AppColors.coralShadow : AppColors.pillShadow,
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: value,
            hint: Text(
              hint,
              style: AppTypography.sans(
                  size: 12.5, color: AppColors.subTextOf(context)),
            ),
            icon: Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: active ? Colors.white : AppColors.subTextOf(context),
            ),
            dropdownColor: AppColors.surfaceOf(context),
            style: AppTypography.sans(
              size: 12.5,
              weight: FontWeight.w500,
              color: AppColors.inkOf(context),
            ),
            selectedItemBuilder: (ctx) => items
                .map((item) => Align(
                      alignment: Alignment.centerLeft,
                      child: DefaultTextStyle(
                        style: AppTypography.sans(
                          size: 12.5,
                          weight: FontWeight.w500,
                          color: active ? Colors.white : AppColors.inkOf(ctx),
                        ),
                        child: item.child,
                      ),
                    ))
                .toList(),
            items: items,
            onChanged: onChanged,
          ),
        ),
      ),
    );
  }
}
