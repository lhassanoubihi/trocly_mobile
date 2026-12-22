import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../core/network/trocly_http.dart';
import 'auth_controller.dart';
import '../core/i18n/app_translations.dart';

class MeetingModel {
  final String id;
  final String offerId;
  final String initiatorId;
  final String initiatorName;
  final String responderId;
  final String responderName;
  final String proposedLocation;
  final DateTime scheduledAt;
  final DateTime expiresAt;
  final String status;
  final String? qrPayloadInitiator;
  final String? qrPayloadResponder;
  final String? myQrPayloadField;
  final DateTime? initiatorScannedAt;
  final DateTime? responderScannedAt;
  final String? cancelReason;
  final String? cancelledById;

  MeetingModel({
    required this.id,
    required this.offerId,
    required this.initiatorId,
    required this.initiatorName,
    required this.responderId,
    required this.responderName,
    required this.proposedLocation,
    required this.scheduledAt,
    required this.expiresAt,
    required this.status,
    this.qrPayloadInitiator,
    this.qrPayloadResponder,
    this.myQrPayloadField,
    this.initiatorScannedAt,
    this.responderScannedAt,
    this.cancelReason,
    this.cancelledById,
  });

  bool isInitiator(String uid) => initiatorId == uid;

  String get statusLabel {
    switch (status) {
      case 'proposed':
        return 'En attente';
      case 'accepted':
        return 'Confirmé';
      case 'validated':
      case 'completed':
        return 'Validé';
      case 'cancelled':
        return 'Annulé';
      case 'expired':
        return 'Expiré';
      default:
        return status;
    }
  }

  String partnerName(String uid) =>
      isInitiator(uid) ? responderName : initiatorName;

  String? myQrPayload(String uid) {
    if (myQrPayloadField != null && myQrPayloadField!.isNotEmpty) {
      return myQrPayloadField;
    }
    return isInitiator(uid) ? qrPayloadInitiator : qrPayloadResponder;
  }

  bool iScannedPartner(String uid) =>
      isInitiator(uid) ? initiatorScannedAt != null : responderScannedAt != null;

  bool partnerScannedMe(String uid) =>
      isInitiator(uid) ? responderScannedAt != null : initiatorScannedAt != null;

  factory MeetingModel.fromJson(Map<String, dynamic> json) {
    final scheduled = DateTime.tryParse(json['scheduledAt']?.toString() ?? '')
            ?.toLocal() ??
        DateTime.now();
    final expires = DateTime.tryParse(json['expiresAt']?.toString() ?? '')
            ?.toLocal() ??
        scheduled.add(const Duration(hours: 2));

    return MeetingModel(
      id: json['id']?.toString() ?? '',
      offerId: json['offerId']?.toString() ?? '',
      initiatorId: json['initiator']?['id']?.toString() ?? '',
      initiatorName: json['initiator']?['displayName'] ?? 'Partenaire',
      responderId: json['responder']?['id']?.toString() ?? '',
      responderName: json['responder']?['displayName'] ?? 'Partenaire',
      proposedLocation: json['proposedLocation'] ?? 'Lieu à définir',
      scheduledAt: scheduled,
      expiresAt: expires,
      status: json['status'] ?? 'proposed',
      qrPayloadInitiator: json['qrPayloadInitiator']?.toString(),
      qrPayloadResponder: json['qrPayloadResponder']?.toString(),
      myQrPayloadField: json['myQrPayload']?.toString(),
      initiatorScannedAt: json['initiatorScannedAt'] != null
          ? DateTime.tryParse(json['initiatorScannedAt'].toString())?.toLocal()
          : null,
      responderScannedAt: json['responderScannedAt'] != null
          ? DateTime.tryParse(json['responderScannedAt'].toString())?.toLocal()
          : null,
      cancelReason: json['cancelReason']?.toString(),
      cancelledById: json['cancelledById']?.toString(),
    );
  }
}

class MeetingController extends GetxController {
  final isLoading = false.obs;
  final currentMeeting = Rxn<MeetingModel>();
  final myMeetings = <MeetingModel>[].obs;
  final offerMeetings = <String, MeetingModel>{}.obs;
  final qrCodeData = ''.obs;
  final validationSuccess = false.obs;
  final errorMessage = ''.obs;

  /// Returns the unique active meeting (proposed or accepted) for an offer/chat, or null.
  MeetingModel? activeMeetingForOffer(String offerId) {
    final m = offerMeetings[offerId];
    if (m == null) return null;
    if (m.status == 'proposed' || m.status == 'accepted') {
      return m;
    }
    return null;
  }

  /// Fetch latest meeting for a specific offer/chat and update reactive map.
  Future<MeetingModel?> fetchOfferMeeting(String offerId) async {
    if (_auth.authToken.value.isEmpty || offerId.isEmpty) return null;
    try {
      final resp = await TroclyHttp.get(
        '/meetings/offer/${Uri.encodeComponent(offerId)}',
      );
      if (resp.statusCode == 200) {
        final List data = jsonDecode(resp.body);
        if (data.isEmpty) {
          offerMeetings.remove(offerId);
          return null;
        }
        final list = data
            .map((e) => MeetingModel.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        final active = list.firstWhereOrNull(
          (m) => m.status == 'proposed' || m.status == 'accepted',
        );
        final chosen = active ?? list.first;
        offerMeetings[offerId] = chosen;
        offerMeetings.refresh();
        return chosen;
      }
    } catch (e) {
      debugPrint('Error fetchOfferMeeting: $e');
    }
    return null;
  }

  /// Apply a real-time WebSocket meeting update immediately across ChatScreen & QrScreen.
  void handleRealtimeMeetingUpdate(MeetingModel meeting) {
    if (meeting.offerId.isNotEmpty) {
      offerMeetings[meeting.offerId] = meeting;
      offerMeetings.refresh();
    }
    final cur = currentMeeting.value;
    if (cur != null &&
        (cur.id == meeting.id ||
            (meeting.offerId.isNotEmpty && cur.offerId == meeting.offerId))) {
      currentMeeting.value = meeting;
      currentMeeting.refresh();
    }
    final idx = myMeetings.indexWhere((m) => m.id == meeting.id);
    if (idx != -1) {
      myMeetings[idx] = meeting;
      myMeetings.refresh();
    } else {
      myMeetings.insert(0, meeting);
    }
  }

  AuthController get _auth => Get.find<AuthController>();


  /// D1 - Propose a meeting (place + scheduledAt)
  Future<MeetingModel?> proposeMeeting({
    required String offerId,
    required String place,
    required DateTime scheduledAt,
    String? responderId,
  }) async {
    isLoading.value = true;
    errorMessage.value = '';
    try {
      final resp = await TroclyHttp.post(
        '/meetings',
        body: jsonEncode({
          'offerId': offerId,
          'proposedLocation': place,
          'scheduledAt': scheduledAt.toUtc().toIso8601String(),
          if (responderId != null && responderId.isNotEmpty)
            'responderId': responderId,
        }),
      );
      if (resp.statusCode == 200 || resp.statusCode == 201) {
        final meeting = MeetingModel.fromJson(jsonDecode(resp.body));
        currentMeeting.value = meeting;
        if (meeting.offerId.isNotEmpty) {
          offerMeetings[meeting.offerId] = meeting;
          offerMeetings.refresh();
        }
        return meeting;
      } else {
        final err = jsonDecode(resp.body);
        errorMessage.value = TroclyHttp.extractErrorMessage(err) ??
            ArabicContentHelper.msg(
              'Erreur lors de la création',
              'خطأ أثناء الإنشاء',
            );
        Get.snackbar('error'.tr, errorMessage.value);
        return null;
      }
    } catch (e) {
      errorMessage.value = TroclyHttp.networkErrorMessage();
      Get.snackbar(
        ArabicContentHelper.msg('Erreur réseau', 'خطأ في الشبكة'),
        ArabicContentHelper.msg(
          'Impossible de joindre le serveur.',
          'تعذر الاتصال بالخادم.',
        ),
      );
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> fetchMyMeetings() async {
    if (_auth.authToken.value.isEmpty) return;
    isLoading.value = true;
    try {
      final resp = await TroclyHttp.get(
        '/meetings/my-meetings',
      );
      if (resp.statusCode == 200) {
        final List list = jsonDecode(resp.body);
        myMeetings.value = list.map((e) => MeetingModel.fromJson(e)).toList();
      }
    } catch (e) {
      debugPrint('Error fetchMyMeetings: $e');
    } finally {
      isLoading.value = false;
    }
  }

  Future<MeetingModel?> fetchMeeting(String meetingId) async {
    isLoading.value = true;
    errorMessage.value = '';
    try {
      final resp = await TroclyHttp.get(
        '/meetings/${Uri.encodeComponent(meetingId)}',
      );
      if (resp.statusCode == 200) {
        final meeting = MeetingModel.fromJson(jsonDecode(resp.body));
        currentMeeting.value = meeting;
        qrCodeData.value = meeting.myQrPayload(_auth.userId.value) ?? '';
        handleRealtimeMeetingUpdate(meeting);
        return meeting;
      }
      return null;
    } catch (e) {
      debugPrint('Error fetchMeeting: $e');
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  /// D2 - Accept a proposed meeting and retrieve signed QR payloads
  Future<MeetingModel?> acceptMeeting(String meetingId) async {
    isLoading.value = true;
    errorMessage.value = '';
    try {
      final resp = await TroclyHttp.post(
        '/meetings/${Uri.encodeComponent(meetingId)}/accept',
      );
      if (resp.statusCode == 200 || resp.statusCode == 201) {
        final meeting = MeetingModel.fromJson(jsonDecode(resp.body));
        currentMeeting.value = meeting;
        qrCodeData.value = meeting.myQrPayload(_auth.userId.value) ?? '';
        handleRealtimeMeetingUpdate(meeting);
        return meeting;
      } else {
        final err = jsonDecode(resp.body);
        errorMessage.value = TroclyHttp.extractErrorMessage(err) ??
            ArabicContentHelper.msg('Action impossible', 'تعذر تنفيذ العملية');
        Get.snackbar('error'.tr, errorMessage.value);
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

  /// Cancel a proposed or accepted meeting and notify the partner
  Future<MeetingModel?> cancelMeeting(String meetingId, {String? reason}) async {
    isLoading.value = true;
    errorMessage.value = '';
    try {
      final resp = await TroclyHttp.post(
        '/meetings/${Uri.encodeComponent(meetingId)}/cancel',
        body: jsonEncode({
          if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
        }),
      );
      if (resp.statusCode == 200 || resp.statusCode == 201) {
        final meeting = MeetingModel.fromJson(jsonDecode(resp.body));
        currentMeeting.value = meeting;
        qrCodeData.value = '';
        handleRealtimeMeetingUpdate(meeting);
        await fetchMyMeetings();
        return meeting;
      } else {
        final err = jsonDecode(resp.body);
        errorMessage.value = TroclyHttp.extractErrorMessage(err) ??
            ArabicContentHelper.msg('Annulation impossible', 'تعذر الإلغاء');
        Get.snackbar('error'.tr, errorMessage.value);
        return null;
      }
    } catch (e) {
      Get.snackbar(
        ArabicContentHelper.msg('Erreur réseau', 'خطأ في الشبكة'),
        ArabicContentHelper.msg(
          'Impossible d\'annuler le rendez-vous.',
          'تعذر إلغاء الموعد.',
        ),
      );
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  /// Feature 2 - Fetch Optimal, Equidistant & Safe Meeting Point suggestions
  Future<Map<String, dynamic>?> fetchOptimalMeetingPoint({
    String? offerId,
    String? partnerId,
  }) async {
    if (_auth.authToken.value.isEmpty) return null;
    try {
      final qs = <String, String>{};
      if (offerId != null && offerId.isNotEmpty) qs['offerId'] = offerId;
      if (partnerId != null && partnerId.isNotEmpty) qs['partnerId'] = partnerId;
      final resp = await TroclyHttp.get(
        '/meetings/optimal-point',
        queryParameters: qs.isEmpty ? null : qs,
      );
      if (resp.statusCode == 200) {
        return Map<String, dynamic>.from(jsonDecode(resp.body));
      }
    } catch (e) {
      debugPrint('fetchOptimalMeetingPoint warning: $e');
    }
    return null;
  }

  /// D3 - Submit scanned partner QR payload
  Future<MeetingModel?> validateQRScan({required String scannedData}) async {
    isLoading.value = true;
    errorMessage.value = '';
    try {
      final resp = await TroclyHttp.post(
        '/meetings/qr/scan',
        body: jsonEncode({'payload': scannedData.trim()}),
      );
      if (resp.statusCode == 200 || resp.statusCode == 201) {
        final meeting = MeetingModel.fromJson(jsonDecode(resp.body));
        currentMeeting.value = meeting;
        validationSuccess.value =
            meeting.status == 'validated' || meeting.status == 'completed';
        if (validationSuccess.value) {
          Get.snackbar(
            ArabicContentHelper.msg('Échange validé', 'تم تأكيد المقايضة'),
            ArabicContentHelper.msg(
              'Double scan confirmé !',
              'تم تأكيد المسح المزدوج!',
            ),
          );
        } else {
          Get.snackbar(
            ArabicContentHelper.msg('Scan enregistré (1/2)', 'تم تسجيل المسح (1/2)'),
            ArabicContentHelper.msg(
              'Demandez maintenant à votre partenaire de scanner votre QR.',
              'اطلب الآن من شريكك مسح رمز QR الخاص بك.',
            ),
          );
        }
        return meeting;
      } else {
        final err = jsonDecode(resp.body);
        errorMessage.value = TroclyHttp.extractErrorMessage(err) ??
            ArabicContentHelper.msg('QR code invalide', 'رمز QR غير صالح');
        Get.snackbar(
          ArabicContentHelper.msg('Scan refusé', 'تم رفض المسح'),
          errorMessage.value,
        );
        return null;
      }
    } catch (e) {
      errorMessage.value = TroclyHttp.networkErrorMessage();
      Get.snackbar(
        ArabicContentHelper.msg('Erreur réseau', 'خطأ في الشبكة'),
        ArabicContentHelper.msg(
          'Impossible de valider le code QR.',
          'تعذر التحقق من رمز QR.',
        ),
      );
      return null;
    } finally {
      isLoading.value = false;
    }
  }
}
