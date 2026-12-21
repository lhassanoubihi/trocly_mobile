import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../core/network/trocly_http.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'auth_controller.dart';
import 'cycles_controller.dart';
import 'meeting_controller.dart';
import '../core/constants/api_constants.dart';
import '../core/i18n/app_translations.dart';
import '../core/theme/app_colors.dart';
import '../core/widgets/in_app_toast.dart';

class ConversationModel {
  final String offerId;
  final String otherUserId;
  final String otherUserName;
  final String lastMessage;
  final String offerStatus;
  final double soulte;
  final bool isResponder;
  final String itemSummary;
  final DateTime? lastMessageAt;
  final int unreadCount;

  ConversationModel({
    required this.offerId,
    this.otherUserId = '',
    required this.otherUserName,
    required this.lastMessage,
    required this.offerStatus,
    this.soulte = 0,
    this.isResponder = false,
    this.itemSummary = '',
    this.lastMessageAt,
    this.unreadCount = 0,
  });

  factory ConversationModel.fromJson(Map<String, dynamic> json) {
    return ConversationModel(
      offerId: json['offerId']?.toString() ?? json['id']?.toString() ?? '',
      otherUserId: json['otherUser']?['id']?.toString() ?? '',
      otherUserName: json['otherUser']?['displayName'] ??
          ArabicContentHelper.msg('Membre Trocly', 'عضو تروكلي'),
      lastMessage: json['lastMessage'] ?? '',
      offerStatus: json['status'] ?? 'pending',
      soulte: json['soulte'] != null
          ? double.tryParse(json['soulte'].toString()) ?? 0
          : 0,
      isResponder: json['isResponder'] == true,
      itemSummary: (json['itemSummary'] ?? '')
          .toString()
          .replaceAll('⇄', ' contre ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim(),
      lastMessageAt: json['lastMessageAt'] != null
          ? DateTime.tryParse(json['lastMessageAt'].toString())
          : null,
      unreadCount: json['unreadCount'] is int ? json['unreadCount'] : 0,
    );
  }
}

class ChatMessage {
  final String id;
  final String senderId;
  final String senderName;
  final String content;
  final DateTime timestamp;
  final bool isOwn;
  final DateTime? readAt;

  ChatMessage({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.content,
    required this.timestamp,
    required this.isOwn,
    this.readAt,
  });

  bool get isMe => isOwn;
  bool get isRead => readAt != null;

  String get timestampStr =>
      '${timestamp.hour.toString().padLeft(2, '0')}:${timestamp.minute.toString().padLeft(2, '0')}';

  factory ChatMessage.fromJson(Map<String, dynamic> json, String currentUserId) {
    final senderId =
        json['senderId']?.toString() ?? json['sender']?['id']?.toString() ?? '';
    final senderName =
        json['senderName'] ??
        json['sender']?['displayName'] ??
        ArabicContentHelper.msg('Membre', 'عضو');
    final rawTime = json['createdAt'] ?? json['timestamp'];
    return ChatMessage(
      id: json['id']?.toString() ?? '',
      senderId: senderId,
      senderName: senderName,
      content: json['content'] ?? '',
      timestamp: rawTime != null
          ? (DateTime.tryParse(rawTime.toString())?.toLocal() ?? DateTime.now())
          : DateTime.now(),
      isOwn: senderId.isNotEmpty && senderId == currentUserId,
      readAt: json['readAt'] != null
          ? DateTime.tryParse(json['readAt'].toString())
          : null,
    );
  }
}

class ChatController extends GetxController {
  final messages = <ChatMessage>[].obs;
  final conversations = <ConversationModel>[].obs;
  final typingUsers = <String>[].obs;
  final isLoading = false.obs;
  final isMessagesLoading = false.obs;
  final isConnected = false.obs;
  final unreadCount = 0.obs;
  final externalChatProvider = 'firebase-cloud-firestore'.obs;

  io.Socket? _socket;
  String? _activeOfferId;
  String? _socketToken;
  Timer? _typingTimer;
  int _loadGeneration = 0;
  Worker? _authWorker;

  String? get activeOfferId => _activeOfferId;

  @override
  void onInit() {
    super.onInit();
    if (Get.isRegistered<AuthController>()) {
      _authWorker = ever<String>(_auth.authToken, (token) {
        if (token.isNotEmpty) {
          ensureGlobalSocket();
          fetchUnreadCount();
        } else {
          disconnectGlobalSocket();
          unreadCount.value = 0;
          conversations.clear();
        }
      });
      if (_auth.authToken.value.isNotEmpty) {
        ensureGlobalSocket();
        fetchUnreadCount();
      }
    }
  }

  String get _apiUrl => ApiConstants.baseUrl;

  AuthController get _auth => Get.find<AuthController>();


  String get _currentUserId => _auth.userId.value;

  Future<void> fetchConversations() async {
    if (_auth.authToken.value.isEmpty) return;
    isLoading.value = true;
    try {
      final resp = await TroclyHttp.get(
        '/messages/conversations',
      );
      if (resp.statusCode == 200) {
        final List data = jsonDecode(resp.body);
        conversations.value =
            data.map((e) => ConversationModel.fromJson(e)).toList();
      }
      await fetchUnreadCount();
    } catch (e) {
      debugPrint('Error fetchConversations: $e');
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> fetchUnreadCount() async {
    if (_auth.authToken.value.isEmpty) return;
    try {
      final resp = await TroclyHttp.get(
        '/messages/unread/count',
      );
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        unreadCount.value = data['unreadCount'] ?? 0;
      }
    } catch (e) {
      debugPrint('Error fetchUnreadCount: $e');
    }
  }

  Future<void> loadMessages(String offerId) async {
    if (_auth.authToken.value.isEmpty) return;
    final generation = ++_loadGeneration;
    isMessagesLoading.value = true;
    try {
      // Discover active external real-time chat provider (Firebase / Supabase / Pusher)
      TroclyHttp.get('/messages/config').then((cfgResp) {
        if (generation != _loadGeneration) return;
        if (cfgResp.statusCode == 200) {
          final cfg = TroclyHttp.tryDecodeJson(cfgResp.body);
          if (cfg is Map && cfg['provider'] != null) {
            externalChatProvider.value = cfg['provider'].toString();
          }
        }
      }).catchError((_) {});

      final resp = await TroclyHttp.get(
        '/messages/offer/${Uri.encodeComponent(offerId)}',
        queryParameters: {'page': '1', 'limit': '50'},
      );
      // A newer load superseded this one: discard stale history.
      if (generation != _loadGeneration) return;
      if (resp.statusCode == 200) {
        final decoded = TroclyHttp.tryDecodeJson(resp.body);
        final List data = decoded is List ? decoded : const [];
        messages.value = data
            .whereType<Map>()
            .map((e) => ChatMessage.fromJson(
                Map<String, dynamic>.from(e), _currentUserId))
            .toList();
        // Only mark as read after the history was successfully loaded.
        await markOfferRead(offerId);
      }
    } catch (e) {
      debugPrint('Error loadMessages: $e');
    } finally {
      if (generation == _loadGeneration) {
        isMessagesLoading.value = false;
      }
    }
  }

  static String formatPreviewText(String raw) {
    if (raw.startsWith('[PHOTO:')) {
      return ArabicContentHelper.isArabic ? '📷 صورة' : '📷 Photo';
    }
    if (raw.startsWith('[LIEU:')) {
      return '📍 ${raw.substring(6, raw.endsWith(']') ? raw.length - 1 : raw.length)}';
    }
    return raw;
  }

  void _updateConversationPreview(
    String offerId,
    String lastMsg, {
    bool incrementUnread = false,
  }) {
    final idx = conversations.indexWhere((c) => c.offerId == offerId);
    if (idx != -1) {
      final old = conversations[idx];
      final updated = ConversationModel(
        offerId: old.offerId,
        otherUserId: old.otherUserId,
        otherUserName: old.otherUserName,
        lastMessage: formatPreviewText(lastMsg),
        offerStatus: old.offerStatus,
        soulte: old.soulte,
        isResponder: old.isResponder,
        itemSummary: old.itemSummary,
        lastMessageAt: DateTime.now(),
        unreadCount: incrementUnread ? old.unreadCount + 1 : 0,
      );
      conversations.removeAt(idx);
      conversations.insert(0, updated);
      conversations.refresh();
    }
  }

  Future<void> markOfferRead(String offerId) async {
    if (_auth.authToken.value.isEmpty) return;
    try {
      final resp = await TroclyHttp.patch(
        '/messages/offer/${Uri.encodeComponent(offerId)}/read',
      );
      if (resp.statusCode < 200 || resp.statusCode >= 300) return;
      // Immediately clear unread count on that conversation locally for snappy UI
      final idx = conversations.indexWhere((c) => c.offerId == offerId);
      if (idx != -1 && conversations[idx].unreadCount > 0) {
        final old = conversations[idx];
        conversations[idx] = ConversationModel(
          offerId: old.offerId,
          otherUserId: old.otherUserId,
          otherUserName: old.otherUserName,
          lastMessage: old.lastMessage,
          offerStatus: old.offerStatus,
          soulte: old.soulte,
          isResponder: old.isResponder,
          itemSummary: old.itemSummary,
          lastMessageAt: old.lastMessageAt,
          unreadCount: 0,
        );
        conversations.refresh();
      }
      await fetchUnreadCount();
    } catch (_) {}
  }

  /// Maintains ONE persistent real-time Socket.IO connection for the logged-in user.
  /// Receives live messages, unread badge increments, meeting status updates, and top toast alerts.
  void ensureGlobalSocket() {
    if (WidgetsBinding.instance.runtimeType.toString().contains('Test')) return;
    final token = _auth.authToken.value;
    if (token.isEmpty) return;
    if (_socket != null && _socketToken == token) {
      if (!_socket!.connected) {
        _socket!.connect();
      }
      return;
    }

    _tearDownSocket(preserveActiveRoom: true);
    _socketToken = token;

    try {
      final socket = io.io(
        _apiUrl,
        io.OptionBuilder()
            .setTransports(['websocket', 'polling'])
            .setAuth({'token': token})
            .enableReconnection()
            .disableAutoConnect()
            .build(),
      );

      socket.onConnect((_) {
        isConnected.value = true;
        if (_activeOfferId != null && _activeOfferId!.isNotEmpty) {
          socket.emit('join-offer', {'offerId': _activeOfferId});
          socket.emit('mark-read', {'offerId': _activeOfferId});
        }
      });

      socket.onDisconnect((_) {
        isConnected.value = false;
      });

      socket.on('chat-history', (data) {
        if (data is List) {
          messages.value = data
              .map((e) => ChatMessage.fromJson(
                  Map<String, dynamic>.from(e), _currentUserId))
              .toList();
        }
      });

      socket.on('message', (data) {
        if (data is Map) {
          final map = Map<String, dynamic>.from(data);
          final offerId = map['offerId']?.toString() ?? '';
          final msg = ChatMessage.fromJson(map, _currentUserId);
          _updateConversationPreview(
            offerId,
            msg.content,
            incrementUnread: !msg.isOwn && _activeOfferId != offerId,
          );
          if (_activeOfferId != null && offerId == _activeOfferId) {
            if (!messages.any((m) => m.id == msg.id && msg.id.isNotEmpty)) {
              messages.add(msg);
            }
            if (!msg.isOwn) {
              socket.emit('mark-read', {'offerId': offerId});
              markOfferRead(offerId);
            }
          }
        }
      });

      socket.on('new-message-alert', (data) {
        if (data is! Map) return;
        final map = Map<String, dynamic>.from(data);
        final offerId = map['offerId']?.toString() ?? '';
        final senderId = map['senderId']?.toString() ?? '';
        final senderName = map['senderName']?.toString() ??
            ArabicContentHelper.msg('Nouveau message', 'رسالة جديدة');
        final content = map['content']?.toString() ?? '';

        // Never notify the user who sent the message
        if (senderId.isNotEmpty && senderId == _currentUserId) return;

        // If user is NOT currently viewing this exact chat -> increment unread badge + show 4s top toast!
        if (_activeOfferId != offerId) {
          unreadCount.value = unreadCount.value + 1;
          _updateConversationPreview(offerId, content, incrementUnread: true);
          InAppToast.show(
            title: senderName,
            body: formatPreviewText(content),
            icon: Icons.chat_bubble_rounded,
            accentColor: AppColors.accent,
            onTap: () {
              if (offerId.isNotEmpty) {
                Get.toNamed('/chat/$offerId', arguments: {
                  'offerId': offerId,
                  'otherUserName': senderName,
                });
              }
            },
          );
        }
      });

      socket.on('meeting-updated', (data) {
        if (data is! Map) return;
        final map = Map<String, dynamic>.from(data);
        final action = map['action']?.toString() ?? '';
        final actorId = map['actorId']?.toString() ?? '';
        final offerId = map['offerId']?.toString() ?? '';
        final rawMeeting = map['meeting'];
        if (rawMeeting is! Map) return;

        final meeting =
            MeetingModel.fromJson(Map<String, dynamic>.from(rawMeeting));

        if (Get.isRegistered<MeetingController>()) {
          Get.find<MeetingController>().handleRealtimeMeetingUpdate(meeting);
        }

        // Never trigger toast for the user who performed the action
        if (actorId.isNotEmpty && actorId == _currentUserId) return;

        if (action == 'proposed') {
          InAppToast.show(
            title: ArabicContentHelper.msg('Nouvelle proposition de rendez-vous', 'اقتراح موعد جديد'),
            body: ArabicContentHelper.msg('Lieu : ${meeting.proposedLocation}', 'المكان: ${meeting.proposedLocation}'),
            icon: Icons.event_available_rounded,
            accentColor: AppColors.accent,
            onTap: () => Get.toNamed('/my-qr/${meeting.id}'),
          );
        } else if (action == 'accepted') {
          InAppToast.show(
            title: ArabicContentHelper.msg('Rendez-vous confirmé !', 'تم تأكيد الموعد!'),
            body: ArabicContentHelper.msg('Vos codes QR pour ${meeting.proposedLocation} sont prêts.', 'رموز QR الخاصة بك لـ ${meeting.proposedLocation} جاهزة.'),
            icon: Icons.qr_code_2_rounded,
            accentColor: AppColors.success,
            onTap: () => Get.toNamed('/my-qr/${meeting.id}'),
          );
        } else if (action == 'cancelled') {
          InAppToast.show(
            title: ArabicContentHelper.msg('Rendez-vous annulé', 'تم إلغاء الموعد'),
            body: meeting.cancelReason?.isNotEmpty == true
                ? meeting.cancelReason!
                : ArabicContentHelper.msg('Le rendez-vous à ${meeting.proposedLocation} a été annulé.', 'تم إلغاء الموعد في ${meeting.proposedLocation}.'),
            icon: Icons.event_busy_rounded,
            accentColor: AppColors.error,
            onTap: () {
              if (offerId.isNotEmpty) {
                Get.toNamed('/chat/$offerId', arguments: {'offerId': offerId});
              }
            },
          );
        }
      });

      socket.on('users-typing', (data) {
        if (data is Map && data['typingUsers'] is List) {
          typingUsers.value = List<String>.from(data['typingUsers'])
              .where((u) => u != _currentUserId)
              .toList();
        }
      });

      socket.on('messages-read', (data) {
        if (data is Map && data['userId']?.toString() != _currentUserId) {
          final now = DateTime.now();
          messages.value = messages
              .map((m) => m.isOwn && m.readAt == null
                  ? ChatMessage(
                      id: m.id,
                      senderId: m.senderId,
                      senderName: m.senderName,
                      content: m.content,
                      timestamp: m.timestamp,
                      isOwn: m.isOwn,
                      readAt: now,
                    )
                  : m)
              .toList();
        }
      });

      socket.on('error', (data) {
        final msg = (data is Map ? data['message'] : data)?.toString() ?? '';
        if (msg.isNotEmpty) {
          Get.snackbar('Chat', msg);
        }
      });

      socket.on('cycle-updated', (data) {
        if (data is! Map) return;
        final map = Map<String, dynamic>.from(data);
        final action = map['action']?.toString() ?? '';
        final actorId = map['actorId']?.toString() ?? '';
        final actorName = map['actorName']?.toString() ??
            ArabicContentHelper.msg('Membre', 'عضو');
        final rawCycle = map['cycle'];
        if (rawCycle is! Map) return;

        final parsed =
            CycleModel.fromJson(Map<String, dynamic>.from(rawCycle));
        if (Get.isRegistered<CyclesController>()) {
          Get.find<CyclesController>().handleRealtimeCycleUpdate(parsed);
        }

        if (actorId.isNotEmpty && actorId == _currentUserId) return;

        if (action == 'proposed') {
          InAppToast.show(
            title: ArabicContentHelper.msg('Échange à 3 proposé ! 🔄', 'تم اقتراح تبادل ثلاثي! 🔄'),
            body: ArabicContentHelper.msg('$actorName vous invite dans un cycle triangulaire.', '$actorName يدعوك إلى تبادل ثلاثي.'),
            icon: Icons.hub_rounded,
            accentColor: AppColors.accent,
            onTap: () => Get.toNamed('/cycle/${parsed.id}'),
          );
        } else if (action == 'accepted') {
          InAppToast.show(
            title: parsed.status == 'accepted'
                ? ArabicContentHelper.msg('Cycle à 3 confirmé (3/3) ! ✅', 'تم تأكيد التبادل الثلاثي (3/3)! ✅')
                : ArabicContentHelper.msg('Validation reçue (${parsed.acceptedCount}/3)', 'تم استلام التحقق (${parsed.acceptedCount}/3)'),
            body: ArabicContentHelper.msg('$actorName a accepté sa part de l\'échange à 3.', '$actorName قبل حصته من التبادل الثلاثي.'),
            icon: Icons.verified_rounded,
            accentColor: AppColors.success,
            onTap: () => Get.toNamed('/cycle/${parsed.id}'),
          );
        } else if (action == 'message') {
          if (Get.currentRoute != '/cycle/${parsed.id}') {
            InAppToast.show(
              title: ArabicContentHelper.msg('Salon à 3 · $actorName', 'محادثة ثلاثية · $actorName'),
              body: parsed.messages.isNotEmpty
                  ? (parsed.messages.last['content'] ?? '').toString()
                  : ArabicContentHelper.msg('Nouveau message', 'رسالة جديدة'),
              icon: Icons.forum_rounded,
              accentColor: AppColors.accent,
              onTap: () => Get.toNamed('/cycle/${parsed.id}'),
            );
          }
        }
      });

      socket.connect();
      _socket = socket;
    } catch (e) {
      debugPrint('Socket connect error: $e');
    }
  }

  void connectWebSocket(String offerId) {
    final token = _auth.authToken.value;
    if (token.isEmpty) return;

    if (_activeOfferId != null && _activeOfferId != offerId && _socket != null) {
      _socket!.emit('leave-offer', {'offerId': _activeOfferId});
    }
    _activeOfferId = offerId;
    ensureGlobalSocket();
    if (_socket != null && isConnected.value) {
      _socket!.emit('join-offer', {'offerId': offerId});
      _socket!.emit('mark-read', {'offerId': offerId});
    }
  }

  void setTyping(String offerId, bool isTyping) {
    if (_socket != null && isConnected.value) {
      _socket!.emit('typing', {'offerId': offerId, 'isTyping': isTyping});
      _typingTimer?.cancel();
      if (isTyping) {
        _typingTimer = Timer(const Duration(seconds: 3), () {
          _socket?.emit('typing', {'offerId': offerId, 'isTyping': false});
        });
      }
    }
  }

  Future<void> sendMessage(String offerId, String content) async {
    final trimmed = content.trim();
    if (trimmed.isEmpty) return;

    if (_socket != null && isConnected.value) {
      _socket!.emit('send-message', {'offerId': offerId, 'content': trimmed});
      return;
    }

    // REST fallback when socket isn't connected
    try {
      final resp = await TroclyHttp.post(
        '/messages/offer/${Uri.encodeComponent(offerId)}',
        body: jsonEncode({'content': trimmed}),
      );
      if (resp.statusCode == 200 || resp.statusCode == 201) {
        final data = jsonDecode(resp.body);
        final msg = ChatMessage.fromJson(data, _currentUserId);
        if (!messages.any((m) => m.id == msg.id)) {
          messages.add(msg);
        }
      }
    } catch (e) {
      debugPrint('Error sendMessage REST fallback: $e');
    }
  }

  void disconnectWebSocket({bool silent = false}) {
    _typingTimer?.cancel();
    if (_socket != null && _activeOfferId != null) {
      _socket!.emit('leave-offer', {'offerId': _activeOfferId});
    }
    _activeOfferId = null;
    typingUsers.clear();
  }

  void disconnect() => disconnectGlobalSocket();

  /// Tears down the socket transport. The active offer room is preserved
  /// by default so a token rotation or reconnect rejoins it on connect;
  /// [disconnectGlobalSocket] clears it (logout / controller close).
  void _tearDownSocket({bool preserveActiveRoom = true}) {
    _typingTimer?.cancel();
    if (_socket != null) {
      if (_activeOfferId != null) {
        _socket!.emit('leave-offer', {'offerId': _activeOfferId});
      }
      _socket!.dispose();
      _socket = null;
    }
    _socketToken = null;
    if (!preserveActiveRoom) _activeOfferId = null;
    isConnected.value = false;
    typingUsers.clear();
  }

  void disconnectGlobalSocket() => _tearDownSocket(preserveActiveRoom: false);

  @override
  void onClose() {
    _authWorker?.dispose();
    disconnectGlobalSocket();
    super.onClose();
  }
}
