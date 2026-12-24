/// Plain Dart models for GC friend requests, direct conversations and messages.
library;

enum GCFriendRequestStatus { pending, accepted, declined, cancelled }

class GCFriendRequest {
  final String id;
  final String senderId;
  final String receiverId;
  final GCFriendRequestStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;

  const GCFriendRequest({
    required this.id,
    required this.senderId,
    required this.receiverId,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
  });

  factory GCFriendRequest.fromMap(Map<String, dynamic> map) {
    return GCFriendRequest(
      id: map['id'] as String,
      senderId: map['sender_id'] as String,
      receiverId: map['receiver_id'] as String,
      status: GCFriendRequestStatus.values.firstWhere(
        (value) => value.name == map['status'],
        orElse: () => GCFriendRequestStatus.pending,
      ),
      createdAt: _date(map['created_at']),
      updatedAt: _date(map['updated_at']),
    );
  }
}

class GCConversation {
  final String id;
  final String userLow;
  final String userHigh;
  final DateTime createdAt;
  final String? lastMessagePreview;
  final DateTime? lastMessageAt;

  const GCConversation({
    required this.id,
    required this.userLow,
    required this.userHigh,
    required this.createdAt,
    this.lastMessagePreview,
    this.lastMessageAt,
  });

  factory GCConversation.fromMap(Map<String, dynamic> map) {
    return GCConversation(
      id: map['id'] as String,
      userLow: map['user_low'] as String,
      userHigh: map['user_high'] as String,
      createdAt: _date(map['created_at']),
      lastMessagePreview: map['last_message_preview'] as String?,
      lastMessageAt: map['last_message_at'] == null ? null : _date(map['last_message_at']),
    );
  }

  String otherUserId(String currentUserId) {
    if (currentUserId == userLow) return userHigh;
    if (currentUserId == userHigh) return userLow;
    throw ArgumentError.value(
      currentUserId,
      'currentUserId',
      'User is not a participant in this conversation.',
    );
  }
}

enum GCMessageType { text, image, video, gif }

class GCMessage {
  final String id;
  final String conversationId;
  final String senderId;
  final GCMessageType type;
  final String? body;
  final String? mediaPath;
  final String? mediaMimeType;
  final int? mediaSizeBytes;
  final String? replyToId;
  final int reactionRevision;
  final int pinRevision;
  final DateTime createdAt;

  const GCMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.type,
    required this.body,
    required this.mediaPath,
    required this.mediaMimeType,
    required this.mediaSizeBytes,
    this.replyToId,
    this.reactionRevision = 0,
    this.pinRevision = 0,
    required this.createdAt,
  });

  factory GCMessage.fromMap(Map<String, dynamic> map) {
    return GCMessage(
      id: map['id'] as String,
      conversationId: map['conversation_id'] as String,
      senderId: map['sender_id'] as String,
      type: GCMessageType.values.firstWhere(
        (value) => value.name == map['message_type'],
        orElse: () => GCMessageType.text,
      ),
      body: map['body'] as String?,
      mediaPath: map['media_path'] as String?,
      mediaMimeType: map['media_mime_type'] as String?,
      mediaSizeBytes: (map['media_size_bytes'] as num?)?.toInt(),
      replyToId: map['reply_to_id'] as String?,
      reactionRevision: (map['reaction_revision'] as num?)?.toInt() ?? 0,
      pinRevision: (map['pin_revision'] as num?)?.toInt() ?? 0,
      createdAt: _date(map['created_at']),
    );
  }

  bool get isMedia => type != GCMessageType.text;
}

DateTime _date(Object? value) {
  if (value is String) {
    return DateTime.tryParse(value) ?? DateTime.fromMillisecondsSinceEpoch(0);
  }
  return DateTime.fromMillisecondsSinceEpoch(0);
}
