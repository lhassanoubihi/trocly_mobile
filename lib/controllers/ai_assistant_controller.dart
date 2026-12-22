import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../core/constants/api_constants.dart';
import '../core/network/trocly_http.dart';
import '../core/i18n/app_translations.dart';
import '../core/services/tts_service.dart';
import '../core/services/voice_recorder_service.dart';
import 'auth_controller.dart';
import 'listings_controller.dart';

class AiAssistantListingHit {
  final ListingModel listing;
  final bool sameCity;
  final double? distanceKm;
  final String matchType;

  const AiAssistantListingHit({
    required this.listing,
    this.sameCity = false,
    this.distanceKm,
    this.matchType = 'offers_item',
  });

  factory AiAssistantListingHit.fromJson(Map<String, dynamic> json) {
    final distRaw = json['distanceKm'];
    return AiAssistantListingHit(
      listing: ListingModel.fromJson(json),
      sameCity: json['sameCity'] == true,
      distanceKm: distRaw is num
          ? distRaw.toDouble()
          : double.tryParse(distRaw?.toString() ?? ''),
      matchType: (json['matchType'] ?? 'offers_item').toString(),
    );
  }
}

class AiChatMessage {
  final String id;
  final bool isUser;
  final String text;
  final bool isVoice;
  final Uint8List? imageBytes;
  final String language;
  final String detectedQuery;
  final List<AiAssistantListingHit> hits;
  final DateTime createdAt;

  AiChatMessage({
    required this.id,
    required this.isUser,
    required this.text,
    this.isVoice = false,
    this.imageBytes,
    this.language = 'fr',
    this.detectedQuery = '',
    this.hits = const [],
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();
}

class AiAssistantController extends GetxController {
  /// Optional injected transport (used by tests). Null in production:
  /// requests then go through [TroclyHttp] (timeout + auth refresh).
  final http.Client? client;
  final VoiceRecorderGateway recorder;
  final TtsGateway tts;
  final ImagePicker imagePicker;

  AiAssistantController({
    this.client,
    VoiceRecorderGateway? recorder,
    TtsGateway? tts,
    ImagePicker? imagePicker,
  })  :
        recorder = recorder ?? RealVoiceRecorderGateway(),
        tts = tts ?? RealTtsGateway(),
        imagePicker = imagePicker ?? ImagePicker();

  final messages = <AiChatMessage>[].obs;
  final suggestions = <String>[].obs;
  final isSending = false.obs;
  final isRecording = false.obs;
  final isRecordingPaused = false.obs;
  final recordingSeconds = 0.obs;
  final speakingMessageId = ''.obs;
  final errorMessage = ''.obs;

  Timer? _recordTimer;

  @override
  void onInit() {
    super.onInit();
    _seedWelcomeMessage();
  }

  void _seedWelcomeMessage() {
    final isAr = ArabicContentHelper.isArabic;
    final city = _currentCityName();
    messages.assignAll([
      AiChatMessage(
        id: 'welcome',
        isUser: false,
        language: isAr ? 'ar' : 'fr',
        text: isAr
            ? 'مرحباً! أنا مساعد تروكلي الذكي (Gemini) 🇲🇦\nتحدث معي بالدارجة أو العربية أو الفرنسية (كتابةً، بالصوت 🎤، أو أرسل صورة للغرض 📷)، ويمكنني أيضاً قراءة الرد صوتياً 🔊!'
            : 'Bonjour ! Je suis l’assistant IA Trocly (Gemini) 🇲🇦\nÉcrivez-moi, parlez-moi en vocal 🎤 ou envoyez une photo 📷 en Darija, Arabe ou Français (ex. « veste femme taille M » ou « سبرديلة 42 ديال الرجال »), et écoutez mes réponses 🔊 !',
      ),
    ]);
    suggestions.assignAll(
      isAr
          ? [
              'بغيت سترة ديال النساء مقاس M فـ $city',
              'واش كاين شي كاسك ولا طابليط قريب ليا؟',
              'شنو كاين فـ ENSAM؟',
            ]
          : [
              'Je cherche des vêtements femme taille M à $city',
              'بغيت سبرديلة 42 ديال الرجال قريبة ليا',
              'Montre-moi les casques ou vélos à $city',
            ],
    );
  }

  void resetConversation() {
    tts.stop();
    speakingMessageId.value = '';
    _seedWelcomeMessage();
  }

  Future<void> toggleSpeak(AiChatMessage msg) async {
    if (speakingMessageId.value == msg.id) {
      await tts.stop();
      speakingMessageId.value = '';
      return;
    }
    speakingMessageId.value = msg.id;
    await tts.speak(
      msg.text,
      language: msg.language,
      onComplete: () {
        if (speakingMessageId.value == msg.id) {
          speakingMessageId.value = '';
        }
      },
    );
  }

  String _currentCityName() {
    if (Get.isRegistered<ListingsController>()) {
      final c = Get.find<ListingsController>().selectedCity.value;
      if (c.trim().isNotEmpty) return c.trim();
    }
    if (Get.isRegistered<AuthController>()) {
      final c = Get.find<AuthController>().selectedCity.value;
      if (c.trim().isNotEmpty) return c.trim();
    }
    return 'Meknès';
  }

  Future<http.Response> _postJson(
    String path,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) {
    final injected = client;
    if (injected != null) {
      return injected.post(
        Uri.parse('${ApiConstants.baseUrl}$path'),
        headers: {'Content-Type': 'application/json', ...?headers},
        body: jsonEncode(body),
      );
    }
    return TroclyHttp.post(path, body: body, headers: headers);
  }

  int? _currentCityId() {
    if (Get.isRegistered<ListingsController>()) {
      return Get.find<ListingsController>().selectedCityId.value;
    }
    return null;
  }

  List<Map<String, String>> _recentHistory() {
    return messages
        .where((m) => m.id != 'welcome' && m.text.trim().isNotEmpty)
        .toList()
        .reversed
        .take(6)
        .toList()
        .reversed
        .map((m) => {
              'role': m.isUser ? 'user' : 'assistant',
              'text': m.text,
            })
        .toList();
  }

  Future<void> sendText(String rawText) async {
    final text = rawText.trim();
    if (text.isEmpty || isSending.value) return;

    errorMessage.value = '';
    final history = _recentHistory();
    final msgId = 'u-${DateTime.now().microsecondsSinceEpoch}';
    messages.add(AiChatMessage(id: msgId, isUser: true, text: text));

    await _dispatchToBackend(
      userMsgId: msgId,
      message: text,
      history: history,
    );
  }

  Future<void> pickAndSendPhoto({ImageSource source = ImageSource.gallery}) async {
    if (isSending.value || isRecording.value) return;
    try {
      final picked = await imagePicker.pickImage(
        source: source,
        maxWidth: 800,
        maxHeight: 800,
        imageQuality: 80,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      final lower = picked.name.toLowerCase();
      final mime = lower.endsWith('.png')
          ? 'image/png'
          : lower.endsWith('.webp')
              ? 'image/webp'
              : 'image/jpeg';
      await sendPhotoBytes(bytes, mimeType: mime);
    } catch (_) {
      errorMessage.value = ArabicContentHelper.isArabic
          ? 'تعذر فتح الصورة.'
          : 'Impossible d’ouvrir la photo.';
    }
  }

  Future<void> sendPhotoBytes(
    Uint8List bytes, {
    String mimeType = 'image/jpeg',
    String? caption,
  }) async {
    if (bytes.isEmpty || isSending.value) return;
    errorMessage.value = '';
    final isAr = ArabicContentHelper.isArabic;
    final label = (caption != null && caption.trim().isNotEmpty)
        ? caption.trim()
        : (isAr ? '📷 بحث بالصورة...' : '📷 Recherche par photo…');
    final history = _recentHistory();
    final msgId = 'img-${DateTime.now().microsecondsSinceEpoch}';
    messages.add(
      AiChatMessage(
        id: msgId,
        isUser: true,
        text: label,
        imageBytes: bytes,
      ),
    );

    await _dispatchToBackend(
      userMsgId: msgId,
      message: caption?.trim().isNotEmpty == true ? caption!.trim() : null,
      imageBase64: base64Encode(bytes),
      imageMimeType: mimeType,
      history: history,
    );
  }

  Future<void> startVoiceRecording() async {
    if (isRecording.value || isSending.value) return;
    errorMessage.value = '';
    await tts.stop();
    speakingMessageId.value = '';
    try {
      await recorder.start();
      isRecording.value = true;
      isRecordingPaused.value = false;
      recordingSeconds.value = 0;
      _recordTimer?.cancel();
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (isRecordingPaused.value) return;
        recordingSeconds.value++;
        if (recordingSeconds.value >= 25) {
          stopAndSendVoice();
        }
      });
    } catch (e) {
      isRecording.value = false;
      final isAr = ArabicContentHelper.isArabic;
      errorMessage.value = isAr
          ? 'تعذر الوصول إلى الميكروفون. يرجى السماح بصلاحية الصوت.'
          : 'Impossible d’accéder au microphone. Autorisez le micro dans votre navigateur ou téléphone.';
    }
  }

  Future<void> togglePauseVoiceRecording() async {
    if (!isRecording.value) return;
    if (isRecordingPaused.value) {
      try {
        await recorder.resume();
        isRecordingPaused.value = false;
      } catch (_) {}
    } else {
      try {
        await recorder.pause();
        isRecordingPaused.value = true;
      } catch (_) {}
    }
  }

  Future<void> cancelVoiceRecording() async {
    _recordTimer?.cancel();
    _recordTimer = null;
    isRecording.value = false;
    isRecordingPaused.value = false;
    recordingSeconds.value = 0;
    try {
      await recorder.cancel();
    } catch (_) {}
  }

  Future<void> stopAndSendVoice() async {
    if (!isRecording.value) return;
    _recordTimer?.cancel();
    _recordTimer = null;
    isRecording.value = false;
    isRecordingPaused.value = false;
    final secs = recordingSeconds.value;
    recordingSeconds.value = 0;

    RecordedVoiceClip? clip;
    try {
      clip = await recorder.stop();
    } catch (e) {
      errorMessage.value = ArabicContentHelper.isArabic
          ? 'فشل تسجيل الصوت.'
          : 'Échec de l’enregistrement vocal.';
      return;
    }

    if (clip == null || clip.bytes.isEmpty) {
      return;
    }

    final isAr = ArabicContentHelper.isArabic;
    final placeholder = isAr
        ? 'رسالة صوتية (${secs > 0 ? secs : 1} ث)...'
        : 'Message vocal (${secs > 0 ? secs : 1}s)...';
    final history = _recentHistory();
    final msgId = 'v-${DateTime.now().microsecondsSinceEpoch}';

    messages.add(
      AiChatMessage(
        id: msgId,
        isUser: true,
        isVoice: true,
        text: placeholder,
      ),
    );

    await _dispatchToBackend(
      userMsgId: msgId,
      audioBase64: base64Encode(clip.bytes),
      audioMimeType: clip.mimeType,
      history: history,
    );
  }

  Future<void> _dispatchToBackend({
    required String userMsgId,
    String? message,
    String? audioBase64,
    String? audioMimeType,
    String? imageBase64,
    String? imageMimeType,
    required List<Map<String, String>> history,
  }) async {
    isSending.value = true;
    try {
      final payload = <String, dynamic>{
        'userCity': _currentCityName(),
        'history': history,
      };
      if (message != null) payload['message'] = message;
      if (audioBase64 != null) payload['audioBase64'] = audioBase64;
      if (audioMimeType != null) payload['audioMimeType'] = audioMimeType;
      if (imageBase64 != null) payload['imageBase64'] = imageBase64;
      if (imageMimeType != null) payload['imageMimeType'] = imageMimeType;
      final cid = _currentCityId();
      if (cid != null) payload['userCityId'] = cid;

      final resp = await _postJson('/listings/ai-chat', payload);

      if (resp.statusCode == 200 || resp.statusCode == 201) {
        final data = Map<String, dynamic>.from(jsonDecode(resp.body));
        final transcript = (data['transcript'] ?? '').toString().trim();
        if ((audioBase64 != null || imageBase64 != null) && transcript.isNotEmpty) {
          final idx = messages.indexWhere((m) => m.id == userMsgId);
          if (idx != -1) {
            final prev = messages[idx];
            messages[idx] = AiChatMessage(
              id: prev.id,
              isUser: true,
              isVoice: prev.isVoice,
              imageBytes: prev.imageBytes,
              text: transcript,
              createdAt: prev.createdAt,
            );
          }
        }

        final rawListings = (data['listings'] as List?) ?? const [];
        final hits = rawListings
            .whereType<Map>()
            .map((e) => AiAssistantListingHit.fromJson(Map<String, dynamic>.from(e)))
            .toList();

        final rawSuggestions = (data['suggestions'] as List?) ?? const [];
        if (rawSuggestions.isNotEmpty) {
          suggestions.assignAll(
            rawSuggestions.map((s) => s.toString()).where((s) => s.trim().isNotEmpty),
          );
        }

        messages.add(
          AiChatMessage(
            id: 'a-${DateTime.now().microsecondsSinceEpoch}',
            isUser: false,
            text: (data['reply'] ?? '').toString(),
            language: (data['language'] ?? 'fr').toString(),
            detectedQuery: (data['detectedQuery'] ?? '').toString(),
            hits: hits,
          ),
        );
      } else {
        String errText = ArabicContentHelper.isArabic
            ? 'تعذر الاتصال بالمساعد الذكي حالياً.'
            : 'L’assistant IA est momentanément indisponible.';
        try {
          final errJson = jsonDecode(resp.body);
          if (errJson is Map) {
            errText =
                TroclyHttp.extractErrorMessage(errJson, fallback: errText) ??
                    errText;
          }
        } catch (_) {}
        messages.add(
          AiChatMessage(
            id: 'err-${DateTime.now().microsecondsSinceEpoch}',
            isUser: false,
            text: errText,
          ),
        );
      }
    } catch (e) {
      messages.add(
        AiChatMessage(
          id: 'err-${DateTime.now().microsecondsSinceEpoch}',
          isUser: false,
          text: ArabicContentHelper.isArabic
              ? 'خطأ في الشبكة. تحقق من اتصالك بالإنترنت.'
              : 'Erreur réseau. Vérifiez votre connexion Internet.',
        ),
      );
    } finally {
      isSending.value = false;
    }
  }

  Future<bool> createWishlistAlert(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) return false;
    if (!Get.isRegistered<AuthController>()) return false;
    final token = Get.find<AuthController>().authToken.value;
    if (token.isEmpty) {
      Get.toNamed('/login');
      return false;
    }
    try {
      final cid = _currentCityId();
      final bodyMap = <String, dynamic>{'title': clean};
      if (cid != null) bodyMap['cityId'] = cid;
      final resp = await _postJson(
        '/wishlists',
        bodyMap,
        headers: {'Authorization': 'Bearer $token'},
      );
      return resp.statusCode == 200 || resp.statusCode == 201;
    } catch (_) {
      return false;
    }
  }

  @override
  void onClose() {
    _recordTimer?.cancel();
    tts.stop();
    recorder.dispose();
    super.onClose();
  }
}
