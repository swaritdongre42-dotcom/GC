/// Supabase operations for GC's friend and direct-message features.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:path_provider/path_provider.dart';

import 'gc_social_models.dart';
import 'gc_profile.dart';

class GCSocialBackend {
  GCSocialBackend._();

  static SupabaseClient get _client => Supabase.instance.client;

  static String get _userId {
    final id = _client.auth.currentUser?.id;
    if (id == null) throw AuthException('Please sign in to continue.');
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

  static Future<void> unfriend(String targetUserId) async {
    await _client.rpc('gc_unfriend', params: {'target_user': targetUserId});
  }

  static Future<void> blockUser(String targetUserId) async {
    await _client.rpc('gc_block_user', params: {'target_user': targetUserId});
  }

  static Future<List<String>> fetchBlockedUserIds() async {
    final rows = await _client.from('gc_user_blocks')
        .select('blocked_id')
        .eq('blocker_id', _userId)
        .order('created_at', ascending: false);
    return rows.map((row) => row['blocked_id'] as String).toList(growable: false);
  }

  static Future<void> unblockUser(String targetUserId) async {
    await _client.rpc('gc_unblock_user', params: {'target_user': targetUserId});
  }

  static Future<bool> isBlockedByMe(String targetUserId) async {
    final row = await _client.from('gc_user_blocks')
        .select('blocked_id')
        .eq('blocker_id', _userId)
        .eq('blocked_id', targetUserId)
        .maybeSingle();
    return row != null;
  }

  static Future<bool> isBlockedBetween(String targetUserId) async {
    final value = await _client.rpc('gc_is_blocked_between', params: {
      'user_a': _userId,
      'user_b': targetUserId,
    });
    return value == true;
  }

  static Future<void> muteUser(String targetUserId) async {
    if (targetUserId == _userId) throw ArgumentError('You cannot mute your own account.');
    await _client.from('gc_user_mutes').upsert({
      'muter_id': _userId,
      'muted_id': targetUserId,
    }, onConflict: 'muter_id,muted_id', ignoreDuplicates: true);
  }

  static Future<void> unmuteUser(String targetUserId) async {
    await _client.from('gc_user_mutes')
        .delete()
        .eq('muter_id', _userId)
        .eq('muted_id', targetUserId);
  }

  static Future<List<String>> fetchMutedUserIds() async {
    final rows = await _client.from('gc_user_mutes')
        .select('muted_id')
        .eq('muter_id', _userId)
        .order('created_at', ascending: false);
    return rows.map((row) => row['muted_id'] as String).toList(growable: false);
  }

  static Future<bool> isMutedByMe(String targetUserId) async {
    final row = await _client.from('gc_user_mutes')
        .select('muted_id')
        .eq('muter_id', _userId)
        .eq('muted_id', targetUserId)
        .maybeSingle();
    return row != null;
  }

  static Future<bool> canViewProfileContent(String profileOwnerId) async {
    final value = await _client.rpc('gc_can_view_profile_content', params: {
      'profile_owner': profileOwnerId,
    });
    return value == true;
  }

  static Future<int> fetchFriendCount(String userId) async {
    final value = await _client.rpc('gc_friend_count', params: {'target_user': userId});
    return (value as num).toInt();
  }

  static Future<File> _followingCacheFile(String userId) async {
    final root = await getApplicationSupportDirectory();
    final directory = Directory('${root.path}/gc_social_cache');
    if (!await directory.exists()) await directory.create(recursive: true);
    return File('${directory.path}/following-$userId.json');
  }

  /// Returns the signed-in user and their accepted friends. A small local
  /// copy lets the Following feed open offline after its first successful sync.
  static Future<List<String>> fetchFollowingUserIds() async {
    final userId = _userId;
    try {
      final friends = await fetchProfileFriends(userId);
      final blocked = await fetchBlockedUserIds();
      final blockedSet = blocked.toSet();
      final ids = <String>{
        userId,
        ...friends.map((friend) => friend.id).where((id) => !blockedSet.contains(id)),
      }.toList(growable: false);
      try {
        final file = await _followingCacheFile(userId);
        await file.writeAsString(jsonEncode(ids), flush: true);
      } catch (_) {}
      return ids;
    } catch (error) {
      try {
        final file = await _followingCacheFile(userId);
        if (await file.exists()) {
          final raw = jsonDecode(await file.readAsString()) as List<dynamic>;
          final cached = raw.whereType<String>().toSet()..add(userId);
          return cached.toList(growable: false);
        }
      } catch (_) {}
      rethrow;
    }
  }

  static Future<List<GCProfile>> fetchProfileFriends(String profileId) async {
    try {
      final rows = await _client.rpc(
        'gc_list_profile_friends',
        params: {'target_user': profileId},
      );
      return (rows as List)
          .map((row) => GCProfile.fromMap(Map<String, dynamic>.from(row as Map)))
          .toList(growable: false);
    } catch (_) {
      // The signed-in user's own accepted friendships can still be displayed
      // if the profile-friends RPC has not refreshed in PostgREST yet.
      if (profileId != _userId) rethrow;
      final links = await _client.from('gc_friend_requests')
          .select('sender_id,receiver_id')
          .eq('status', 'accepted')
          .or('sender_id.eq.$profileId,receiver_id.eq.$profileId');
      final friendIds = links.map((row) {
        return row['sender_id'] == profileId
            ? row['receiver_id'] as String
            : row['sender_id'] as String;
      }).toSet().toList();
      if (friendIds.isEmpty) return const [];
      final profiles = await _client.from('profiles').select()
          .inFilter('id', friendIds);
      final result = profiles.map((row) => GCProfile.fromMap(
        Map<String, dynamic>.from(row),
      )).toList(growable: false);
      result.sort((a, b) => a.username.toLowerCase().compareTo(b.username.toLowerCase()));
      return result;
    }
  }

  static Future<GCConversation> getOrCreateDirectConversation(String targetUserId) async {
    final row = await _client.rpc(
      'gc_get_or_create_direct_conversation',
      params: {'target_user': targetUserId},
    );
    return GCConversation.fromMap(Map<String, dynamic>.from(row as Map));
  }

  static Future<Map<String, dynamic>?> fetchConversationPreferences(String conversationId) async {
    final row = await _client
        .from('gc_conversation_preferences')
        .select('nickname,theme')
        .eq('conversation_id', conversationId)
        .eq('user_id', _userId)
        .maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  }

  static Future<void> saveConversationPreferences({
    required String conversationId,
    String? nickname,
    String? theme,
  }) async {
    final values = <String, dynamic>{
      'conversation_id': conversationId,
      'user_id': _userId,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    if (nickname != null) values['nickname'] = nickname.trim().isEmpty ? null : nickname.trim();
    if (theme != null) values['theme'] = theme;
    await _client.from('gc_conversation_preferences').upsert(
      values,
      onConflict: 'conversation_id,user_id',
    );
  }

  static Future<Map<String, dynamic>?> fetchSharedChatTheme(String conversationId) async {
    final row = await _client.from('gc_shared_chat_themes')
        .select('preset,background_path,updated_at')
        .eq('conversation_id', conversationId)
        .maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  }

  static Future<void> saveSharedChatTheme({
    required String conversationId,
    required String preset,
    String? backgroundPath,
  }) async {
    await _client.from('gc_shared_chat_themes').upsert({
      'conversation_id': conversationId,
      'preset': preset,
      'background_path': backgroundPath,
      'updated_by': _userId,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'conversation_id');
  }

  static Future<String> uploadSharedChatBackground({
    required String conversationId,
    required Uint8List bytes,
    required String extension,
  }) async {
    if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
      throw ArgumentError('Choose an image smaller than 5 MB.');
    }
    final ext = extension.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    const mime = {'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'webp': 'image/webp'};
    final contentType = mime[ext];
    if (contentType == null) throw ArgumentError('Choose a JPG, PNG or WebP image.');
    final path = '$conversationId/${DateTime.now().microsecondsSinceEpoch}.$ext';
    await _client.storage.from('gc-chat-themes').uploadBinary(
      path, bytes, fileOptions: FileOptions(contentType: contentType, upsert: false),
    );
    return path;
  }

  static Future<String> createSharedChatBackgroundUrl(String path) {
    return _client.storage.from('gc-chat-themes').createSignedUrl(path, 3600);
  }

  static Stream<List<Map<String, dynamic>>> watchSharedChatTheme(String conversationId) {
    return _client.from('gc_shared_chat_themes')
        .stream(primaryKey: ['conversation_id'])
        .eq('conversation_id', conversationId);
  }

  static Future<List<GCConversation>> fetchConversations() async {
    final memberships = await _client
        .from('gc_conversation_members')
        .select('conversation:gc_conversations!inner(id,user_low,user_high,created_at)')
        .eq('user_id', _userId);
    final conversations = memberships
        .map((row) => Map<String, dynamic>.from(row['conversation'] as Map))
        .toList(growable: true);
    if (conversations.isEmpty) return const [];

    final ids = conversations.map((row) => row['id'] as String).toList();
    final messageRows = await _client
        .from('gc_messages')
        .select('conversation_id,body,message_type,created_at')
        .inFilter('conversation_id', ids)
        .order('created_at', ascending: false);

    final latestByConversation = <String, Map<String, dynamic>>{};
    for (final message in messageRows) {
      final id = message['conversation_id'] as String;
      latestByConversation.putIfAbsent(id, () => Map<String, dynamic>.from(message));
    }

    final active = <GCConversation>[];
    for (final row in conversations) {
      final latest = latestByConversation[row['id'] as String];
      if (latest == null) continue;
      final type = latest['message_type'] as String? ?? 'text';
      final body = latest['body'] as String?;
      final preview = switch (type) {
        'image' => 'Photo',
        'gif' => 'GIF',
        'video' => 'Video',
        _ => body ?? 'Message',
      };
      active.add(GCConversation.fromMap({
        ...row,
        'last_message_preview': preview,
        'last_message_at': latest['created_at'],
      }));
    }
    active.sort((a, b) =>
        (b.lastMessageAt ?? b.createdAt).compareTo(a.lastMessageAt ?? a.createdAt));
    return active;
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

  static Future<void> unsendMessage(String messageId) async {
    final row = await _client
        .from('gc_messages')
        .select('media_path')
        .eq('id', messageId)
        .eq('sender_id', _userId)
        .maybeSingle();
    if (row == null) throw StateError('This message can no longer be unsent.');
    await _client
        .from('gc_messages')
        .delete()
        .eq('id', messageId)
        .eq('sender_id', _userId);
    final path = row['media_path'] as String?;
    if (path != null) {
      try {
        await _client.storage.from('gc-chat-media').remove([path]);
      } catch (_) {
        // The message is already removed; an orphaned media object can be
        // cleaned up separately if storage is temporarily unavailable.
      }
    }
  }

  static RealtimeChannel watchInboxMessages(void Function(Map<String, dynamic> message) onMessage) {
    final channel = _client.channel('gc-inbox-$_userId');
    channel
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'gc_messages',
          callback: (payload) => onMessage(Map<String, dynamic>.from(payload.newRecord)),
        )
        .subscribe();
    return channel;
  }

  static Future<void> stopWatchingInbox(RealtimeChannel channel) async {
    await _client.removeChannel(channel);
  }

  /// Ephemeral typing events are broadcast over Realtime and are never stored.
  static RealtimeChannel watchTyping(
    String conversationId,
    void Function(bool typing) onTyping,
  ) {
    final channel = _client.channel('gc-typing-$conversationId');
    channel.onBroadcast(
      event: 'typing',
      callback: (payload) {
        final typing = payload['typing'];
        if (typing is bool) onTyping(typing);
      },
    );
    channel.subscribe();
    return channel;
  }

  static Future<void> sendTyping(RealtimeChannel channel, bool typing) async {
    await channel.sendBroadcastMessage(
      event: 'typing',
      payload: {'typing': typing},
    );
  }

  static Future<void> stopWatchingTyping(RealtimeChannel channel) async {
    await _client.removeChannel(channel);
  }

  static const Set<String> _messageReactions = {
    '❤️', '😂', '😮', '😢', '👍', '🙏', '🔥',
  };

  static Future<List<Map<String, dynamic>>> fetchMessageReactions(
    List<String> messageIds,
  ) async {
    if (messageIds.isEmpty) return const [];
    final rows = await _client.from('gc_message_reactions')
        .select('message_id,user_id,reaction')
        .inFilter('message_id', messageIds);
    return rows.map((row) => Map<String, dynamic>.from(row)).toList(growable: false);
  }

  static Future<void> toggleMessageReaction({
    required String conversationId,
    required String messageId,
    required String reaction,
  }) async {
    if (!_messageReactions.contains(reaction)) {
      throw ArgumentError('That reaction is not available.');
    }
    final existing = await _client.from('gc_message_reactions')
        .select('reaction')
        .eq('conversation_id', conversationId)
        .eq('message_id', messageId)
        .eq('user_id', _userId)
        .maybeSingle();
    if (existing?['reaction'] == reaction) {
      await _client.from('gc_message_reactions')
          .delete()
          .eq('conversation_id', conversationId)
          .eq('message_id', messageId)
          .eq('user_id', _userId);
      return;
    }
    await _client.from('gc_message_reactions').upsert({
      'conversation_id': conversationId,
      'message_id': messageId,
      'user_id': _userId,
      'reaction': reaction,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'message_id,user_id');
  }

  static Future<void> pinMessage({
    required String conversationId,
    required String messageId,
  }) async {
    await _client.from('gc_pinned_messages').upsert({
      'conversation_id': conversationId,
      'message_id': messageId,
      'pinned_by': _userId,
    }, onConflict: 'conversation_id,message_id', ignoreDuplicates: true);
  }

  static Future<void> unpinMessage({
    required String conversationId,
    required String messageId,
  }) async {
    await _client.from('gc_pinned_messages')
        .delete()
        .eq('conversation_id', conversationId)
        .eq('message_id', messageId);
  }

  static Future<List<Map<String, dynamic>>> fetchPinnedMessages(String conversationId) async {
    final pins = await _client.from('gc_pinned_messages')
        .select('message_id,pinned_at')
        .eq('conversation_id', conversationId)
        .order('pinned_at', ascending: false);
    if (pins.isEmpty) return const [];
    final ids = pins.map((row) => row['message_id'] as String).toList(growable: false);
    final messages = await _client.from('gc_messages')
        .select()
        .inFilter('id', ids);
    final byId = {
      for (final row in messages)
        row['id'] as String: Map<String, dynamic>.from(row),
    };
    return pins.map((pin) => {
      'message_id': pin['message_id'],
      'pinned_at': pin['pinned_at'],
      'message': byId[pin['message_id']],
    }).where((row) => row['message'] != null).toList(growable: false);
  }

  static Stream<List<Map<String, dynamic>>> watchPinnedMessages(String conversationId) {
    return _client.from('gc_pinned_messages')
        .stream(primaryKey: ['conversation_id', 'message_id'])
        .eq('conversation_id', conversationId)
        .order('pinned_at', ascending: false);
  }

  static Future<GCMessage> sendTextMessage({
    required String conversationId,
    required String text,
    String? replyToId,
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
          'reply_to_id': replyToId,
        })
        .select()
        .single();
    return GCMessage.fromMap(row);
  }

  static Future<GCMessage> uploadMediaMessage({
    required String conversationId,
    required Uint8List bytes,
    required String extension,
    required String mimeType,
    required GCMessageType type,
    String? replyToId,
  }) async {
    if (type == GCMessageType.text) {
      throw ArgumentError('Media upload requires an image, GIF or video type.');
    }
    if (bytes.isEmpty || bytes.length > 25 * 1024 * 1024) {
      throw ArgumentError('Choose a media file smaller than 25 MB.');
    }
    const allowed = {
      'image/jpeg', 'image/png', 'image/webp', 'image/gif',
      'video/mp4', 'video/webm', 'video/quicktime',
    };
    if (!allowed.contains(mimeType)) {
      throw ArgumentError('This media format is not supported.');
    }
    final userId = _userId;
    final suffix = Random.secure().nextInt(1 << 32).toRadixString(16);
    final safeExtension = extension.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final path = '$conversationId/$userId/${DateTime.now().microsecondsSinceEpoch}_$suffix.$safeExtension';

    await _client.storage.from('gc-chat-media').uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(contentType: mimeType, upsert: false),
    );
    try {
      final row = await _client
          .from('gc_messages')
          .insert({
            'conversation_id': conversationId,
            'sender_id': userId,
            'message_type': type.name,
            'media_path': path,
            'media_mime_type': mimeType,
            'media_size_bytes': bytes.length,
            'reply_to_id': replyToId,
          })
          .select()
          .single();
      return GCMessage.fromMap(row);
    } catch (_) {
      await _client.storage.from('gc-chat-media').remove([path]);
      rethrow;
    }
  }

  static Future<String> createMediaUrl(String path) {
    return _client.storage.from('gc-chat-media').createSignedUrl(path, 86400);
  }

  static Stream<List<Map<String, dynamic>>> watchMessages(
    String conversationId,
  ) {
    return _client
        .from('gc_messages')
        .stream(primaryKey: ['id'])
        .eq('conversation_id', conversationId)
        .order('created_at', ascending: false);
  }
}
