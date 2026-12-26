/// Read and update GC's in-app post and reel notifications.
library;

import 'package:supabase_flutter/supabase_flutter.dart';

class GCContentNotification {
  final String id;
  final String postId;
  final String eventType;
  final String? commentPreview;
  final DateTime createdAt;
  final DateTime? readAt;
  final String username;
  final String fullName;
  final String? avatarUrl;
  final bool isReel;

  const GCContentNotification({
    required this.id,
    required this.postId,
    required this.eventType,
    required this.commentPreview,
    required this.createdAt,
    required this.readAt,
    required this.username,
    required this.fullName,
    required this.avatarUrl,
    required this.isReel,
  });

  bool get isRead => readAt != null;

  factory GCContentNotification.fromMap(Map<String, dynamic> row) {
    final actor = Map<String, dynamic>.from(row['profiles'] as Map);
    final post = Map<String, dynamic>.from(row['gc_content_posts'] as Map);
    return GCContentNotification(
      id: row['id'] as String,
      postId: row['post_id'] as String,
      eventType: row['event_type'] as String,
      commentPreview: row['comment_preview'] as String?,
      createdAt: DateTime.parse(row['created_at'] as String),
      readAt: row['read_at'] == null ? null : DateTime.parse(row['read_at'] as String),
      username: actor['username'] as String,
      fullName: actor['full_name'] as String,
      avatarUrl: actor['avatar_url'] as String?,
      isReel: post['content_type'] == 'reel',
    );
  }
}

class GCContentNotificationPreferences {
  final bool likesEnabled;
  final bool commentsEnabled;

  const GCContentNotificationPreferences({
    this.likesEnabled = true,
    this.commentsEnabled = true,
  });

  factory GCContentNotificationPreferences.fromMap(Map<String, dynamic> row) =>
      GCContentNotificationPreferences(
        likesEnabled: row['content_likes_enabled'] as bool? ?? true,
        commentsEnabled: row['content_comments_enabled'] as bool? ?? true,
      );
}

class GCContentNotificationsBackend {
  GCContentNotificationsBackend._();

  static SupabaseClient get _client => Supabase.instance.client;

  static Future<GCContentNotificationPreferences> fetchPreferences() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return const GCContentNotificationPreferences();
    final row = await _client.from('gc_notification_preferences')
        .select('content_likes_enabled,content_comments_enabled')
        .eq('user_id', userId)
        .maybeSingle();
    return row == null
        ? const GCContentNotificationPreferences()
        : GCContentNotificationPreferences.fromMap(Map<String, dynamic>.from(row));
  }

  static Future<void> savePreferences(GCContentNotificationPreferences preferences) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return;
    await _client.from('gc_notification_preferences').upsert({
      'user_id': userId,
      'content_likes_enabled': preferences.likesEnabled,
      'content_comments_enabled': preferences.commentsEnabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'user_id');
  }

  static Future<List<GCContentNotification>> fetchLatest({int limit = 50}) async {
    if (_client.auth.currentUser == null) return const [];
    final rows = await _client
        .from('gc_content_notifications')
        .select(
          'id,post_id,event_type,comment_preview,created_at,read_at,'
          'profiles!gc_content_notifications_actor_id_fkey(username,full_name,avatar_url),'
          'gc_content_posts!gc_content_notifications_post_id_fkey(content_type)',
        )
        .order('created_at', ascending: false)
        .limit(limit);
    return rows
        .map((row) => GCContentNotification.fromMap(Map<String, dynamic>.from(row)))
        .toList(growable: false);
  }

  static Stream<List<Map<String, dynamic>>> watchForCurrentUser() {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return const Stream.empty();
    return _client.from('gc_content_notifications')
        .stream(primaryKey: ['id'])
        .eq('recipient_id', userId);
  }

  static Future<void> markRead(String notificationId) async {
    if (_client.auth.currentUser == null) return;
    await _client
        .from('gc_content_notifications')
        .update({'read_at': DateTime.now().toUtc().toIso8601String()})
        .eq('id', notificationId)
        .isFilter('read_at', null);
  }

  static Future<void> markAllRead() async {
    if (_client.auth.currentUser == null) return;
    await _client
        .from('gc_content_notifications')
        .update({'read_at': DateTime.now().toUtc().toIso8601String()})
        .isFilter('read_at', null);
  }
}
