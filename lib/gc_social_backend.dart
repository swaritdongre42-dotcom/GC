/// Supabase operations for GC's friend and direct-message features.
library;

import 'package:supabase_flutter/supabase_flutter.dart';

import 'gc_social_models.dart';

class GCSocialBackend {
  GCSocialBackend._();

  static SupabaseClient get _client => Supabase.instance.client;

  static String get _userId {
    final id = _client.auth.currentUser?.id;
    if (id == null) throw const AuthException('Please sign in to continue.');
    return id;
  }

  static Future<List<GCFriendRequest>> fetchIncomingRequests() async {
    final rows = await _client
        .from('gc_friend_requests')
        .select()
        .eq('receiver_id', _userId)
        .eq('status', 'pending')
        .order('created_at', ascending: false);
    return rows.map(GCFriendRequest.fromMap).toList(growable: false);
  }

  static Future<List<GCFriendRequest>> fetchOutgoingRequests() async {
    final rows = await _client
        .from('gc_friend_requests')
        .select()
        .eq('sender_id', _userId)
        .eq('status', 'pending')
        .order('created_at', ascending: false);
    return rows.map(GCFriendRequest.fromMap).toList(growable: false);
  }

  static Future<Map<String, dynamic>?> fetchRelationship(String targetUserId) async {
    final rows = await _client
        .from('gc_friend_requests')
        .select()
        .or('and(sender_id.eq.$_userId,receiver_id.eq.$targetUserId),and(sender_id.eq.$targetUserId,receiver_id.eq.$_userId)')
        .order('created_at', ascending: false)
        .limit(1);
    return rows.isEmpty ? null : Map<String, dynamic>.from(rows.first);
  }

  static Future<List<GCFriendRequest>> fetchAcceptedFriendships() async {
    final rows = await _client
        .from('gc_friend_requests')
        .select()
        .eq('status', 'accepted')
        .or('sender_id.eq.$_userId,receiver_id.eq.$_userId')
        .order('updated_at', ascending: false);
    return rows.map(GCFriendRequest.fromMap).toList(growable: false);
  }

  static Future<void> sendFriendRequest(String targetUserId) async {
    await _client.rpc(
      'gc_send_friend_request',
      params: {'target_user': targetUserId},
    );
  }

  static Future<void> respondToFriendRequest({
    required String requestId,
    required bool accept,
  }) async {
    await _client.rpc(
      'gc_respond_friend_request',
      params: {
        'request_id': requestId,
        'accept_request': accept,
      },
    );
  }

  static Future<void> cancelFriendRequest(String requestId) async {
    await _client.rpc(
      'gc_cancel_friend_request',
      params: {'request_id': requestId},
    );
  }

  static Future<List<GCConversation>> fetchConversations() async {
    final rows = await _client
        .from('gc_conversation_members')
        .select('conversation:gc_conversations!inner(id,user_low,user_high,created_at)')
        .eq('user_id', _userId);
    return rows
        .map((row) => GCConversation.fromMap(
              Map<String, dynamic>.from(row['conversation'] as Map),
            ))
        .toList(growable: false);
  }

  static Future<List<GCMessage>> fetchMessages(
    String conversationId, {
    int limit = 50,
  }) async {
    final safeLimit = limit.clamp(1, 100);
    final rows = await _client
        .from('gc_messages')
        .select()
        .eq('conversation_id', conversationId)
        .order('created_at', ascending: false)
        .limit(safeLimit);
    return rows
        .map(GCMessage.fromMap)
        .toList(growable: false)
        .reversed
        .toList(growable: false);
  }

  static Future<GCMessage> sendTextMessage({
    required String conversationId,
    required String text,
  }) async {
    final body = text.trim();
    if (body.isEmpty) {
      throw ArgumentError.value(text, 'text', 'Message cannot be empty.');
    }
    if (body.length > 4000) {
      throw ArgumentError.value(text, 'text', 'Message is too long.');
    }
    final row = await _client
        .from('gc_messages')
        .insert({
          'conversation_id': conversationId,
          'sender_id': _userId,
          'message_type': 'text',
          'body': body,
        })
        .select()
        .single();
    return GCMessage.fromMap(row);
  }

  static Stream<List<Map<String, dynamic>>> watchMessages(
    String conversationId,
  ) {
    return _client
        .from('gc_messages')
        .stream(primaryKey: ['id'])
        .eq('conversation_id', conversationId)
        .order('created_at');
  }
}
