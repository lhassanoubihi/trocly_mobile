import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import '../core/network/trocly_http.dart';
import 'auth_controller.dart';
import '../core/constants/api_constants.dart';
import '../core/i18n/app_translations.dart';

class CycleStepNode {
  final String listingId;
  final String title;
  final String? titleAr;
  final String category;
  final String condition;
  final String city;
  final List<String> photos;
  final String userId;
  final String userName;

  CycleStepNode({
    required this.listingId,
    required this.title,
    this.titleAr,
    required this.category,
    required this.condition,
    required this.city,
    required this.photos,
    required this.userId,
    required this.userName,
  });

  String get localizedTitle {
    if (ArabicContentHelper.isArabic &&
        titleAr != null &&
        titleAr!.trim().isNotEmpty) {
      return titleAr!.trim();
    }
    return title;
  }

  String get localizedCity => ArabicContentHelper.translateCity(city);
  String get localizedCategory => ArabicContentHelper.translateCategory(category);

  factory CycleStepNode.fromJson(Map<String, dynamic> json) {
    final rawPhotos = json['photos'] is List
        ? (json['photos'] as List)
            .map((e) {
              final url = e.toString().trim();
              if (url.isEmpty) return '';
              if (url.startsWith('http://') || url.startsWith('https://')) {
                return url;
              }
              return '${ApiConstants.baseUrl}${url.startsWith('/') ? url : '/$url'}';
            })
            .where((u) => u.isNotEmpty)
            .toList()
        : <String>[];

    return CycleStepNode(
      listingId: json['listingId']?.toString() ?? '',
      title: json['title']?.toString() ?? 'Objet',
      titleAr: json['titleAr']?.toString(),
      category: json['category']?.toString() ?? '',
      condition: json['condition']?.toString() ?? '',
      city: json['city']?.toString() ?? 'Meknès',
      photos: rawPhotos,
      userId: json['userId']?.toString() ?? '',
      userName: json['userName']?.toString() ?? 'Membre',
    );
  }
}

class CycleModel {
  final String id;
  final String cycleKey;
  final String status;
  final int matchScore;
  final bool isViewerParticipant;
  final String explanationFr;
  final String explanationAr;
  final bool acceptedByA;
  final bool acceptedByB;
  final bool acceptedByC;
  final int acceptedCount;
  final bool myAccepted;
  final String meetingHubName;
  final String meetingHubCity;
  final Map<String, dynamic> qrScans;
  final int qrScansCount;
  final CycleStepNode stepA;
  final CycleStepNode stepB;
  final CycleStepNode stepC;
  final List<Map<String, dynamic>> messages;

  CycleModel({
    required this.id,
    required this.cycleKey,
    required this.status,
    required this.matchScore,
    required this.isViewerParticipant,
    required this.explanationFr,
    required this.explanationAr,
    required this.acceptedByA,
    required this.acceptedByB,
    required this.acceptedByC,
    required this.acceptedCount,
    required this.myAccepted,
    required this.meetingHubName,
    required this.meetingHubCity,
    this.qrScans = const {},
    this.qrScansCount = 0,
    required this.stepA,
    required this.stepB,
    required this.stepC,
    required this.messages,
  });

  factory CycleModel.fromJson(Map<String, dynamic> json) {
    final hub = json['suggestedMeetingPoint'] is Map
        ? Map<String, dynamic>.from(json['suggestedMeetingPoint'])
        : <String, dynamic>{};
    final rawMsgs = json['messages'] is List
        ? (json['messages'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : <Map<String, dynamic>>[];

    final aA = json['acceptedByA'] == true;
    final aB = json['acceptedByB'] == true;
    final aC = json['acceptedByC'] == true;

    return CycleModel(
      id: (json['id'] ?? json['existingCycleId'] ?? '').toString(),
      cycleKey: (json['cycleKey'] ?? '').toString(),
      status: (json['status'] ?? 'detected').toString(),
      matchScore: json['matchScore'] is int ? json['matchScore'] : 86,
      isViewerParticipant: json['isViewerParticipant'] != false,
      explanationFr: (json['explanationFr'] ?? '').toString(),
      explanationAr: (json['explanationAr'] ?? '').toString(),
      acceptedByA: aA,
      acceptedByB: aB,
      acceptedByC: aC,
      acceptedCount: json['acceptedCount'] is int
          ? json['acceptedCount']
          : ((aA ? 1 : 0) + (aB ? 1 : 0) + (aC ? 1 : 0)),
      myAccepted: json['myAccepted'] == true,
      meetingHubName: (hub['name'] ?? 'Lieu public sécurisé').toString(),
      meetingHubCity: (hub['city'] ?? 'Meknès').toString(),
      qrScans: json['qrScans'] is Map
          ? Map<String, dynamic>.from(json['qrScans'])
          : (hub['qrScans'] is Map
              ? Map<String, dynamic>.from(hub['qrScans'])
              : const {}),
      qrScansCount: json['qrScansCount'] is int ? json['qrScansCount'] : 0,
      stepA: CycleStepNode.fromJson(
        Map<String, dynamic>.from(json['stepA'] ?? {}),
      ),
      stepB: CycleStepNode.fromJson(
        Map<String, dynamic>.from(json['stepB'] ?? {}),
      ),
      stepC: CycleStepNode.fromJson(
        Map<String, dynamic>.from(json['stepC'] ?? {}),
      ),
      messages: rawMsgs,
    );
  }
}

class CyclesController extends GetxController {
  final discoveredCycles = <CycleModel>[].obs;
  final myCycles = <CycleModel>[].obs;
  final activeCycle = Rxn<CycleModel>();
  final isLoading = false.obs;
  final isSubmitting = false.obs;

  AuthController get _auth => Get.find<AuthController>();


  Future<void> refreshAll() async {
    if (_auth.authToken.value.isEmpty) {
      discoveredCycles.clear();
      myCycles.clear();
      return;
    }
    isLoading.value = true;
    try {
      await Future.wait([fetchDiscoveredCycles(), fetchMyCycles()]);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> fetchDiscoveredCycles() async {
    if (_auth.authToken.value.isEmpty) return;
    try {
      final resp = await TroclyHttp.get(
        '/cycles/discover?limit=12',
      );
      if (resp.statusCode == 200) {
        final List data = jsonDecode(resp.body);
        discoveredCycles.value = data
            .map((e) => CycleModel.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (e) {
      debugPrint('fetchDiscoveredCycles warning: $e');
    }
  }

  Future<void> fetchMyCycles() async {
    if (_auth.authToken.value.isEmpty) return;
    try {
      final resp = await TroclyHttp.get(
        '/cycles/my',
      );
      if (resp.statusCode == 200) {
        final List data = jsonDecode(resp.body);
        myCycles.value = data
            .map((e) => CycleModel.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (e) {
      debugPrint('fetchMyCycles warning: $e');
    }
  }

  Future<CycleModel?> fetchCycleById(String id) async {
    if (_auth.authToken.value.isEmpty || id.isEmpty) return null;
    try {
      final resp = await TroclyHttp.get(
        '/cycles/${Uri.encodeComponent(id)}',
      );
      if (resp.statusCode == 200) {
        final parsed = CycleModel.fromJson(
          Map<String, dynamic>.from(jsonDecode(resp.body)),
        );
        activeCycle.value = parsed;
        return parsed;
      }
    } catch (e) {
      debugPrint('fetchCycleById warning: $e');
    }
    return null;
  }

  Future<CycleModel?> proposeCycle(CycleModel detected, {String? message}) async {
    isSubmitting.value = true;
    try {
      final resp = await TroclyHttp.post(
        '/cycles/propose',
        body: jsonEncode({
          'listingAId': detected.stepA.listingId,
          'listingBId': detected.stepB.listingId,
          'listingCId': detected.stepC.listingId,
          'matchScore': detected.matchScore,
          if (message != null && message.trim().isNotEmpty)
            'message': message.trim(),
        }),
      );
      if (resp.statusCode == 200 || resp.statusCode == 201) {
        final created = CycleModel.fromJson(
          Map<String, dynamic>.from(jsonDecode(resp.body)),
        );
        activeCycle.value = created;
        await refreshAll();
        return created;
      }
    } catch (e) {
      debugPrint('proposeCycle error: $e');
    } finally {
      isSubmitting.value = false;
    }
    return null;
  }

  Future<CycleModel?> acceptCycle(String cycleId) async {
    isSubmitting.value = true;
    try {
      final resp = await TroclyHttp.patch(
        '/cycles/${Uri.encodeComponent(cycleId)}/accept',
      );
      if (resp.statusCode == 200) {
        final updated = CycleModel.fromJson(
          Map<String, dynamic>.from(jsonDecode(resp.body)),
        );
        handleRealtimeCycleUpdate(updated);
        return updated;
      }
    } catch (e) {
      debugPrint('acceptCycle error: $e');
    } finally {
      isSubmitting.value = false;
    }
    return null;
  }

  Future<CycleModel?> rejectCycle(String cycleId) async {
    isSubmitting.value = true;
    try {
      final resp = await TroclyHttp.patch(
        '/cycles/${Uri.encodeComponent(cycleId)}/reject',
      );
      if (resp.statusCode == 200) {
        final updated = CycleModel.fromJson(
          Map<String, dynamic>.from(jsonDecode(resp.body)),
        );
        handleRealtimeCycleUpdate(updated);
        return updated;
      }
    } catch (e) {
      debugPrint('rejectCycle error: $e');
    } finally {
      isSubmitting.value = false;
    }
    return null;
  }

  Future<CycleModel?> sendCycleMessage(String cycleId, String content) async {
    if (content.trim().isEmpty) return null;
    try {
      final resp = await TroclyHttp.post(
        '/cycles/${Uri.encodeComponent(cycleId)}/messages',
        body: jsonEncode({'content': content.trim()}),
      );
      if (resp.statusCode == 200 || resp.statusCode == 201) {
        final updated = CycleModel.fromJson(
          Map<String, dynamic>.from(jsonDecode(resp.body)),
        );
        handleRealtimeCycleUpdate(updated);
        return updated;
      }
    } catch (e) {
      debugPrint('sendCycleMessage error: $e');
    }
    return null;
  }

  Future<CycleModel?> completeCycle(String cycleId) async {
    isSubmitting.value = true;
    try {
      final resp = await TroclyHttp.patch(
        '/cycles/${Uri.encodeComponent(cycleId)}/complete',
      );
      if (resp.statusCode == 200) {
        final updated = CycleModel.fromJson(
          Map<String, dynamic>.from(jsonDecode(resp.body)),
        );
        handleRealtimeCycleUpdate(updated);
        return updated;
      }
    } catch (e) {
      debugPrint('completeCycle error: $e');
    } finally {
      isSubmitting.value = false;
    }
    return null;
  }

  Future<Map<String, dynamic>?> fetchCycleMeetingPoint(String cycleId) async {
    try {
      final resp = await TroclyHttp.get(
        '/cycles/${Uri.encodeComponent(cycleId)}/meeting-point',
      );
      if (resp.statusCode == 200) {
        return Map<String, dynamic>.from(jsonDecode(resp.body));
      }
    } catch (e) {
      debugPrint('fetchCycleMeetingPoint error: $e');
    }
    return null;
  }

  Future<Map<String, dynamic>?> fetchMyCycleQr(String cycleId) async {
    try {
      final resp = await TroclyHttp.get(
        '/cycles/${Uri.encodeComponent(cycleId)}/qr',
      );
      if (resp.statusCode == 200) {
        return Map<String, dynamic>.from(jsonDecode(resp.body));
      }
    } catch (e) {
      debugPrint('fetchMyCycleQr error: $e');
    }
    return null;
  }

  Future<CycleModel?> scanCycleQr(String cycleId, String payload) async {
    isSubmitting.value = true;
    try {
      final resp = await TroclyHttp.post(
        '/cycles/${Uri.encodeComponent(cycleId)}/scan-qr',
        body: jsonEncode({'payload': payload.trim()}),
      );
      if (resp.statusCode == 200 || resp.statusCode == 201) {
        final updated = CycleModel.fromJson(
          Map<String, dynamic>.from(jsonDecode(resp.body)),
        );
        handleRealtimeCycleUpdate(updated);
        return updated;
      } else {
        final err = jsonDecode(resp.body);
        Get.snackbar(
          ArabicContentHelper.msg('Erreur QR', 'خطأ في رمز QR'),
          TroclyHttp.extractErrorMessage(err) ??
              ArabicContentHelper.msg('QR code invalide', 'رمز QR غير صالح'),
          backgroundColor: Get.theme.colorScheme.error,
          colorText: Get.theme.colorScheme.onError,
        );
      }
    } catch (e) {
      debugPrint('scanCycleQr error: $e');
    } finally {
      isSubmitting.value = false;
    }
    return null;
  }

  void handleRealtimeCycleUpdate(CycleModel updated) {
    final uid = _auth.userId.value;
    final fixedMyAccepted = uid == updated.stepA.userId
        ? updated.acceptedByA
        : uid == updated.stepB.userId
            ? updated.acceptedByB
            : uid == updated.stepC.userId
                ? updated.acceptedByC
                : updated.myAccepted;

    final normalized = CycleModel(
      id: updated.id,
      cycleKey: updated.cycleKey,
      status: updated.status,
      matchScore: updated.matchScore,
      isViewerParticipant: updated.isViewerParticipant,
      explanationFr: updated.explanationFr,
      explanationAr: updated.explanationAr,
      acceptedByA: updated.acceptedByA,
      acceptedByB: updated.acceptedByB,
      acceptedByC: updated.acceptedByC,
      acceptedCount: updated.acceptedCount,
      myAccepted: fixedMyAccepted,
      meetingHubName: updated.meetingHubName,
      meetingHubCity: updated.meetingHubCity,
      qrScans: updated.qrScans,
      qrScansCount: updated.qrScansCount,
      stepA: updated.stepA,
      stepB: updated.stepB,
      stepC: updated.stepC,
      messages: updated.messages,
    );

    if (activeCycle.value?.id == normalized.id) {
      activeCycle.value = normalized;
      activeCycle.refresh();
    }
    final idx = myCycles.indexWhere((c) => c.id == normalized.id);
    if (idx != -1) {
      myCycles[idx] = normalized;
      myCycles.refresh();
    } else if (normalized.id.isNotEmpty) {
      myCycles.insert(0, normalized);
    }
  }
}
