import 'package:flutter_test/flutter_test.dart';
import 'package:gc/gc_social_models.dart';

void main() {
  group('GCFriendRequest', () {
    test('parses request status and participant IDs', () {
      final request = GCFriendRequest.fromMap({
        'id': 'request-1',
        'sender_id': 'user-a',
        'receiver_id': 'user-b',
        'status': 'pending',
        'created_at': '2026-12-10T10:00:00Z',
        'updated_at': '2026-12-10T10:00:00Z',
      });

      expect(request.status, GCFriendRequestStatus.pending);
      expect(request.senderId, 'user-a');
      expect(request.receiverId, 'user-b');
    });
  });

  group('GCConversation', () {
    test('returns the other participant', () {
      const conversation = GCConversation(
        id: 'conversation-1',
        userLow: 'user-a',
        userHigh: 'user-b',
        createdAt: DateTime.utc(2026),
      );

      expect(conversation.otherUserId('user-a'), 'user-b');
      expect(conversation.otherUserId('user-b'), 'user-a');
      expect(() => conversation.otherUserId('user-c'), throwsArgumentError);
    });
  });

  group('GCMessage', () {
    test('recognizes media messages', () {
      final message = GCMessage.fromMap({
        'id': 'message-1',
        'conversation_id': 'conversation-1',
        'sender_id': 'user-a',
        'message_type': 'gif',
        'body': null,
        'media_path': 'conversation-1/user-a/file.gif',
        'media_mime_type': 'image/gif',
        'media_size_bytes': 1024,
        'created_at': '2026-12-10T10:00:00Z',
      });

      expect(message.type, GCMessageType.gif);
      expect(message.isMedia, isTrue);
      expect(message.mediaSizeBytes, 1024);
    });

    test('parses text messages', () {
      final message = GCMessage.fromMap({
        'id': 'message-2',
        'conversation_id': 'conversation-1',
        'sender_id': 'user-a',
        'message_type': 'text',
        'body': 'Hello',
        'created_at': '2026-12-10T10:00:00Z',
      });

      expect(message.type, GCMessageType.text);
      expect(message.isMedia, isFalse);
      expect(message.body, 'Hello');
    });
  });
}
