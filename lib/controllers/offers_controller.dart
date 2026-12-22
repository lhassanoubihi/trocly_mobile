import 'dart:convert';
import 'package:get/get.dart';
import '../core/network/trocly_http.dart';
import 'auth_controller.dart';
import 'listings_controller.dart';
import '../core/constants/api_constants.dart';
import '../core/i18n/app_translations.dart';

class OfferItemModel {
  final String id;
  final String title;
  final String? titleAr;
  final String description;
  final String? descriptionAr;
  final String category;
  final String condition;
  final String city;
  final List<String> photos;
  final String ownerId;
  final String ownerName;
  final double estimatedValue;
  final ListingModel? listingModel;

  OfferItemModel({
    required this.id,
    required this.title,
    this.titleAr,
    this.description = '',
    this.descriptionAr,
    required this.category,
    this.condition = 'bon',
    this.city = 'Meknès',
    this.photos = const [],
    this.ownerId = '',
    this.ownerName = '',
    required this.estimatedValue,
    this.listingModel,
  });

  String get localizedTitle {
    if (ArabicContentHelper.isArabic && titleAr != null && titleAr!.trim().isNotEmpty) {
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

  String get localizedCity => ArabicContentHelper.translateCity(city);
  String get localizedCategory => ArabicContentHelper.translateCategory(category);
  String get localizedCondition => ArabicContentHelper.translateCondition(condition);

  factory OfferItemModel.fromJson(Map<String, dynamic> json) {
    final cityObj = json['city'];
    final cityName = cityObj is Map
        ? (cityObj['name']?.toString() ?? 'Meknès')
        : (cityObj?.toString() ?? 'Meknès');
    final userObj = json['user'];
    final ownerId = userObj is Map
        ? (userObj['id']?.toString() ?? '')
        : (json['userId']?.toString() ?? '');
    final ownerName = userObj is Map
        ? (userObj['displayName']?.toString() ?? '')
        : '';
    final rawPhotos = json['photos'] is List
        ? (json['photos'] as List).map((e) {
            final url = e.toString().trim();
            if (url.isEmpty) return '';
            if (url.startsWith('http://') || url.startsWith('https://')) {
              return url;
            }
            return '${ApiConstants.baseUrl}${url.startsWith('/') ? url : '/$url'}';
          }).where((u) => u.isNotEmpty).toList()
        : <String>[];

    ListingModel? fullModel;
    try {
      fullModel = ListingModel.fromJson(json);
    } catch (_) {}

    return OfferItemModel(
      id: json['id']?.toString() ?? '',
      title: json['title'] ?? '',
      titleAr: (json['titleAr'] ?? json['title_ar'])?.toString(),
      description: json['description'] ?? '',
      descriptionAr: (json['descriptionAr'] ?? json['description_ar'])?.toString(),
      category: json['category'] ?? '',
      condition: json['condition'] ?? 'bon',
      city: cityName,
      photos: rawPhotos,
      ownerId: ownerId,
      ownerName: ownerName,
      estimatedValue:
          double.tryParse(json['estimatedValue']?.toString() ?? '0') ?? 0.0,
      listingModel: fullModel,
    );
  }
}

class OfferModel {
  final String id;
  final String initiatorName;
  final String initiatorId;
  final String responderName;
  final String responderId;
  final List<OfferItemModel> items;
  final double? soulte;
  final String message;
  final String status;
  final DateTime createdAt;

  OfferModel({
    required this.id,
    required this.initiatorName,
    required this.initiatorId,
    this.responderName = 'Membre',
    required this.responderId,
    required this.items,
    this.soulte,
    required this.message,
    required this.status,
    required this.createdAt,
  });

  factory OfferModel.fromJson(Map<String, dynamic> json) {
    return OfferModel(
      id: json['id']?.toString() ?? '',
      initiatorName: json['initiator']?['displayName'] ?? 'Membre',
      initiatorId: json['initiator']?['id']?.toString() ?? '',
      responderName: json['responder']?['displayName'] ?? 'Membre',
      responderId: json['responder']?['id']?.toString() ?? '',
      items: (json['items'] as List? ?? [])
          .where((item) => item['listing'] != null)
          .map((item) => OfferItemModel.fromJson(item['listing']))
          .toList(),
      soulte: json['soulte'] != null
          ? double.tryParse(json['soulte'].toString())
          : null,
      message: json['message'] ?? '',
      status: json['status'] ?? 'pending',
      createdAt: json['createdAt'] != null
          ? (DateTime.tryParse(json['createdAt'].toString())?.toLocal() ??
              DateTime.now())
          : DateTime.now(),
    );
  }
}

class OffersController extends GetxController {
  final receivedOffers = <OfferModel>[].obs;
  final sentOffers = <OfferModel>[].obs;
  final isLoading = false.obs;
  final errorMessage = ''.obs;

  AuthController get _auth => Get.find<AuthController>();


  Future<void> fetchReceivedOffers([String? _]) async {
    if (_auth.authToken.value.isEmpty) return;
    isLoading.value = true;
    try {
      final resp = await TroclyHttp.get(
        '/offers/user/received',
      );
      if (resp.statusCode == 200) {
        final List data = jsonDecode(resp.body);
        receivedOffers.value = data.map((o) => OfferModel.fromJson(o)).toList();
      }
    } catch (e) {
      errorMessage.value = TroclyHttp.networkErrorMessage();
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> fetchSentOffers([String? _]) async {
    if (_auth.authToken.value.isEmpty) return;
    isLoading.value = true;
    try {
      final resp = await TroclyHttp.get(
        '/offers/user/sent',
      );
      if (resp.statusCode == 200) {
        final List data = jsonDecode(resp.body);
        sentOffers.value = data.map((o) => OfferModel.fromJson(o)).toList();
      }
    } catch (e) {
      errorMessage.value = TroclyHttp.networkErrorMessage();
    } finally {
      isLoading.value = false;
    }
  }

  /// Fetch single offer details (status, initiator/responder roles)
  Future<OfferModel?> fetchOfferById(String offerId) async {
    if (_auth.authToken.value.isEmpty) return null;
    try {
      final resp = await TroclyHttp.get(
        '/offers/${Uri.encodeComponent(offerId)}',
      );
      if (resp.statusCode == 200) {
        return OfferModel.fromJson(jsonDecode(resp.body));
      }
    } catch (_) {}
    return null;
  }

  /// C1 - Create multi-object offer (JWT authenticated, mandatory >= 1 item, soultePossible boolean)
  Future<OfferModel?> createOffer({
    required String targetListingId,
    required List<String> offeringListingIds,
    bool soultePossible = false,
    String? message,
  }) async {
    if (offeringListingIds.isEmpty) {
      errorMessage.value = ArabicContentHelper.msg(
        'Veuillez sélectionner au moins un objet à échanger.',
        'يرجى اختيار غرض واحد على الأقل للمقايضة.',
      );
      Get.snackbar(
        ArabicContentHelper.msg('Attention', 'تنبيه'),
        errorMessage.value,
      );
      return null;
    }

    isLoading.value = true;
    errorMessage.value = '';
    try {
      final resp = await TroclyHttp.post(
        '/offers',
        body: jsonEncode({
          'targetListingId': targetListingId,
          'offeringListingIds': offeringListingIds,
          'soultePossible': soultePossible,
          if (message != null && message.isNotEmpty) 'message': message,
        }),
      );
      if (resp.statusCode == 200 || resp.statusCode == 201) {
        final offer = OfferModel.fromJson(jsonDecode(resp.body));
        return offer;
      } else {
        final err = jsonDecode(resp.body);
        errorMessage.value = TroclyHttp.extractErrorMessage(err) ??
            ArabicContentHelper.msg('Envoi impossible', 'تعذر الإرسال');
        Get.snackbar('error'.tr, errorMessage.value);
        return null;
      }
    } catch (e) {
      errorMessage.value = TroclyHttp.networkErrorMessage();
      Get.snackbar(
        ArabicContentHelper.msg('Erreur réseau', 'خطأ في الشبكة'),
        ArabicContentHelper.msg(
          'Impossible d\'envoyer la proposition.',
          'تعذر إرسال العرض.',
        ),
      );
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  /// C3 - Accept offer
  Future<bool> acceptOffer(String offerId, [String? _]) async {
    isLoading.value = true;
    try {
      final resp = await TroclyHttp.patch(
        '/offers/${Uri.encodeComponent(offerId)}/accept',
      );
      if (resp.statusCode == 200) {
        Get.snackbar(
          ArabicContentHelper.msg('Offre acceptée', 'تم قبول العرض'),
          ArabicContentHelper.msg(
            'Vous pouvez maintenant planifier le rendez-vous QR.',
            'يمكنك الآن تحديد موعد رمز QR.',
          ),
        );
        return true;
      } else {
        final err = jsonDecode(resp.body);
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
    } finally {
      isLoading.value = false;
    }
  }

  /// C3 - Reject offer
  Future<bool> rejectOffer(String offerId, [String? _]) async {
    isLoading.value = true;
    try {
      final resp = await TroclyHttp.patch(
        '/offers/${Uri.encodeComponent(offerId)}/reject',
      );
      if (resp.statusCode == 200) {
        Get.snackbar(
          ArabicContentHelper.msg('Offre refusée', 'تم رفض العرض'),
          ArabicContentHelper.msg(
            'La proposition a été déclinée.',
            'تم رفض المقترح.',
          ),
        );
        return true;
      } else {
        final err = jsonDecode(resp.body);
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
    } finally {
      isLoading.value = false;
    }
  }

  /// C2 - Counter-offer (supports soultePossible toggle, zero fixed price)
  Future<OfferModel?> createCounterOffer({
    required String originalOfferId,
    required List<String> counterListingIds,
    double? counterSoulte,
    bool soultePossible = false,
    String? message,
  }) async {
    isLoading.value = true;
    try {
      final resp = await TroclyHttp.post(
        '/offers/${Uri.encodeComponent(originalOfferId)}/counter',
        body: jsonEncode({
          'counterListingIds': counterListingIds,
          'soultePossible': soultePossible,
          if (counterSoulte != null && counterSoulte > 0)
            'counterSoulte': counterSoulte,
          if (message != null && message.isNotEmpty) 'message': message,
        }),
      );
      if (resp.statusCode == 200 || resp.statusCode == 201) {
        final offer = OfferModel.fromJson(jsonDecode(resp.body));
        Get.snackbar(
          ArabicContentHelper.msg('Contre-offre envoyée', 'تم إرسال العرض المقابل'),
          ArabicContentHelper.msg(
            'Votre proposition modifiée a été transmise.',
            'تم إرسال مقترحك المعدّل.',
          ),
        );
        return offer;
      } else {
        final err = jsonDecode(resp.body);
        Get.snackbar(
          'error'.tr,
          TroclyHttp.extractErrorMessage(err) ??
              ArabicContentHelper.msg('Envoi impossible', 'تعذر الإرسال'),
        );
        return null;
      }
    } catch (e) {
      Get.snackbar(
        ArabicContentHelper.msg('Erreur réseau', 'خطأ في الشبكة'),
        TroclyHttp.networkErrorMessage(),
      );
      return null;
    } finally {
      isLoading.value = false;
    }
  }
}
