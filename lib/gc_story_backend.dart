/// Supabase data and private media operations for 24-hour GC Stories.
library;

import 'dart:math';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'gc_social_backend.dart';

class GCStoryItem {
  final String id;
  final String userId;
  final String username;
  final String fullName;
  final String? avatarUrl;
  final String mediaPath;
  final String mediaMimeType;
  final String caption;
  final List<Map<String, dynamic>> overlays;
  final DateTime createdAt;
  final DateTime expiresAt;
  final int viewCount;
  final bool viewedByMe;

  const GCStoryItem({
    required this.id,
    required this.userId,
    required this.username,
    required this.fullName,
    required this.avatarUrl,
    required this.mediaPath,
    required this.mediaMimeType,
    required this.caption,
    required this.overlays,
    required this.createdAt,
    required this.expiresAt,
    required this.viewCount,
    required this.viewedByMe,
  });

  bool get isVideo => mediaMimeType.startsWith('video/');

  factory GCStoryItem.fromMap(
    Map<String, dynamic> row, {
    int viewCount = 0,
    bool viewedByMe = false,
  }) {
    final profile = Map<String, dynamic>.from(row['profiles'] as Map);
    final rawOverlays = row['overlays'];
    final overlays = rawOverlays is List
        ? rawOverlays.map((item) => Map<String, dynamic>.from(item as Map)).toList(growable: false)
        : const <Map<String, dynamic>>[];
    return GCStoryItem(
      id: row['id'] as String,
      userId: row['user_id'] as String,
      username: profile['username'] as String? ?? 'user',
      fullName: profile['full_name'] as String? ?? 'GC user',
      avatarUrl: profile['avatar_url'] as String?,
      mediaPath: row['media_path'] as String,
      mediaMimeType: row['media_mime_type'] as String,
      caption: row['caption'] as String? ?? '',
      overlays: overlays,
      createdAt: DateTime.parse(row['created_at'] as String),
      expiresAt: DateTime.parse(row['expires_at'] as String),
      viewCount: viewCount,
      viewedByMe: viewedByMe,
    );
  }
}

class GCStoryBackend {
  GCStoryBackend._();

  static SupabaseClient get _client => Supabase.instance.client;

  static String get _userId {
    final id = _client.auth.currentUser?.id;
    if (id == null) throw AuthException('Please sign in to continue.');
    return id;
  }

  static Future<List<GCStoryItem>> fetchStories() async {
    final rows = await _client
        .from('gc_stories')
        .select('*, profiles!gc_stories_user_id_fkey(id,username,full_name,avatar_url)')
        .gt('expires_at', DateTime.now().toUtc().toIso8601String())
        .order('created_at', ascending: false)
        .limit(150);
    if (rows.isEmpty) return const [];

    var mutedIds = <String>[];
    try {
      mutedIds = await GCSocialBackend.fetchMutedUserIds();
    } catch (_) {
      // Keep Stories available when the mute-settings migration is not yet applied.
    }
    final visibleRows = mutedIds.isEmpty
        ? rows
        : rows.where((row) => !mutedIds.contains(row['user_id'] as String)).toList();
    if (visibleRows.isEmpty) return const [];

    final ids = visibleRows.map((row) => row['id'] as String).toList(growable: false);
    final viewRows = await _client
        .from('gc_story_views')
        .select('story_id,viewer_id')
        .inFilter('story_id', ids);

    final counts = <String, int>{};
    final viewed = <String>{};
    for (final row in viewRows) {
      final storyId = row['story_id'] as String;
      counts[storyId] = (counts[storyId] ?? 0) + 1;
      if (row['viewer_id'] == _userId) viewed.add(storyId);
    }

    return visibleRows.map((row) {
      final storyId = row['id'] as String;
      return GCStoryItem.fromMap(
        Map<String, dynamic>.from(row),
        viewCount: counts[storyId] ?? 0,
        viewedByMe: viewed.contains(storyId),
      );
    }).toList(growable: false);
  }

  static Future<GCStoryItem> createStory({
    required Uint8List bytes,
    required String extension,
    required String mimeType,
    String caption = '',
    List<Map<String, dynamic>> overlays = const [],
  }) async {
    final userId = _userId;
    if (bytes.isEmpty || bytes.length > 50 * 1024 * 1024) {
      throw ArgumentError('Choose media smaller than 50 MB.');
    }
    const allowed = {
      'image/jpeg', 'image/png', 'image/webp', 'image/gif',
      'video/mp4', 'video/webm', 'video/quicktime',
    };
    if (!allowed.contains(mimeType)) throw ArgumentError('This media format is not supported for Stories.');
    if (caption.trim().length > 700) throw ArgumentError('Story text can be up to 700 characters.');
    if (overlays.length > 20) throw ArgumentError('A story can have up to 20 stickers or text elements.');

    final suffix = Random.secure().nextInt(1 << 32).toRadixString(16);
    final ext = extension.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final path = '$userId/${DateTime.now().microsecondsSinceEpoch}_$suffix.$ext';
    await _client.storage.from('gc-story-media').uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(contentType: mimeType, upsert: false),
    );
    try {
      final row = await _client.from('gc_stories').insert({
        'user_id': userId,
        'media_path': path,
        'media_mime_type': mimeType,
        'caption': caption.trim(),
        'overlays': overlays,
      }).select('*, profiles!gc_stories_user_id_fkey(id,username,full_name,avatar_url)').single();
      return GCStoryItem.fromMap(Map<String, dynamic>.from(row));
    } catch (_) {
      try {
        await _client.storage.from('gc-story-media').remove([path]);
      } catch (_) {}
      rethrow;
    }
  }

  static Future<String> createMediaUrl(String path) {
    return _client.storage.from('gc-story-media').createSignedUrl(path, 3600);
  }

  static Future<void> markViewed(String storyId) async {
    try {
      await _client.from('gc_story_views').insert({
        'story_id': storyId,
        'viewer_id': _userId,
      });
    } on PostgrestException catch (error) {
      // The unique key is the expected result when the user already viewed it.
      if (error.code != '23505') rethrow;
    }
  }

  static Future<void> deleteStory(GCStoryItem story) async {
    if (story.userId != _userId) throw AuthException('You can only delete your own story.');
    await _client.from('gc_stories').delete().eq('id', story.id).eq('user_id', _userId);
    await _client.storage.from('gc-story-media').remove([story.mediaPath]);
  }
}
