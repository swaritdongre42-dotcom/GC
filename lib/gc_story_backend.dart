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

class GCStoryHighlight {
  final String id;
  final String ownerId;
  final String title;
  final int position;
  final String? coverStoryId;
  final List<GCStoryItem> stories;

  const GCStoryHighlight({
    required this.id,
    required this.ownerId,
    required this.title,
    required this.position,
    required this.coverStoryId,
    required this.stories,
  });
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

  static Future<List<GCStoryItem>> fetchOwnStoryArchive() async {
    final userId = _userId;
    final rows = await _client
        .from('gc_stories')
        .select('*, profiles!gc_stories_user_id_fkey(id,username,full_name,avatar_url)')
        .eq('user_id', userId)
        .order('created_at', ascending: false)
        .limit(100);
    return rows.map((row) => GCStoryItem.fromMap(Map<String, dynamic>.from(row))).toList(growable: false);
  }

  static Future<List<GCStoryHighlight>> fetchHighlights(String profileId) async {
    final highlightRows = await _client
        .from('gc_story_highlights')
        .select('id,owner_id,title,position,cover_story_id')
        .eq('owner_id', profileId)
        .order('position');
    if (highlightRows.isEmpty) return const [];

    final highlightIds = highlightRows.map((row) => row['id'] as String).toList(growable: false);
    final itemRows = await _client
        .from('gc_story_highlight_items')
        .select('highlight_id,story_id,position')
        .inFilter('highlight_id', highlightIds)
        .order('position');
    final storyIds = itemRows.map((row) => row['story_id'] as String).toSet().toList(growable: false);
    if (storyIds.isEmpty) {
      return highlightRows.map((row) => GCStoryHighlight(
        id: row['id'] as String,
        ownerId: row['owner_id'] as String,
        title: row['title'] as String,
        position: (row['position'] as num).toInt(),
        coverStoryId: row['cover_story_id'] as String?,
        stories: const [],
      )).toList(growable: false);
    }

    final storyRows = await _client
        .from('gc_stories')
        .select('*, profiles!gc_stories_user_id_fkey(id,username,full_name,avatar_url)')
        .inFilter('id', storyIds);
    final storyById = <String, GCStoryItem>{
      for (final row in storyRows)
        row['id'] as String: GCStoryItem.fromMap(Map<String, dynamic>.from(row)),
    };

    return highlightRows.map((highlight) {
      final id = highlight['id'] as String;
      final orderedStories = itemRows
          .where((row) => row['highlight_id'] == id)
          .map((row) => storyById[row['story_id'] as String])
          .whereType<GCStoryItem>()
          .toList(growable: false);
      return GCStoryHighlight(
        id: id,
        ownerId: highlight['owner_id'] as String,
        title: highlight['title'] as String,
        position: (highlight['position'] as num).toInt(),
        coverStoryId: highlight['cover_story_id'] as String?,
        stories: orderedStories,
      );
    }).toList(growable: false);
  }

  static Future<void> createHighlight({
    required String title,
    required List<String> storyIds,
  }) async {
    final userId = _userId;
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty || cleanTitle.length > 24) {
      throw ArgumentError('Highlight names must be 1–24 characters.');
    }
    if (storyIds.isEmpty || storyIds.length > 20) {
      throw ArgumentError('Choose between 1 and 20 Stories for a Highlight.');
    }
    final uniqueStoryIds = storyIds.toSet().toList(growable: false);
    if (uniqueStoryIds.length != storyIds.length) {
      throw ArgumentError('A Story can only appear once in a Highlight.');
    }

    final existing = await _client.from('gc_story_highlights')
        .select('position')
        .eq('owner_id', userId)
        .order('position');
    if (existing.length >= 8) {
      throw StateError('You can create up to eight Highlights.');
    }
    final used = existing.map((row) => (row['position'] as num).toInt()).toSet();
    final position = [0, 1, 2, 3, 4, 5, 6, 7].firstWhere((value) => !used.contains(value));

    final highlight = await _client.from('gc_story_highlights').insert({
      'owner_id': userId,
      'title': cleanTitle,
      'position': position,
      'cover_story_id': uniqueStoryIds.first,
    }).select('id').single();
    final highlightId = highlight['id'] as String;
    try {
      await _client.from('gc_story_highlight_items').insert([
        for (var index = 0; index < uniqueStoryIds.length; index++)
          {
            'highlight_id': highlightId,
            'story_id': uniqueStoryIds[index],
            'position': index,
          },
      ]);
    } catch (_) {
      try {
        await _client.from('gc_story_highlights').delete().eq('id', highlightId).eq('owner_id', userId);
      } catch (_) {}
      rethrow;
    }
  }

  static Future<void> deleteHighlight(String highlightId) async {
    await _client.from('gc_story_highlights')
        .delete()
        .eq('id', highlightId)
        .eq('owner_id', _userId);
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

  /// Uploads an image used as an independent Story canvas layer.
  /// Layer files live beside the Story's main media so the same bucket policies apply.
  static Future<String> uploadStoryLayerImage({
    required Uint8List bytes,
    required String extension,
    required String mimeType,
  }) async {
    final userId = _userId;
    if (bytes.isEmpty || bytes.length > 10 * 1024 * 1024) {
      throw ArgumentError('Each added Story photo must be 10 MB or smaller.');
    }
    const allowed = {'image/jpeg', 'image/png', 'image/webp'};
    if (!allowed.contains(mimeType)) {
      throw ArgumentError('Story image layers support JPG, PNG and WebP.');
    }
    final suffix = Random.secure().nextInt(1 << 32).toRadixString(16);
    final ext = extension.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final path = '$userId/layers/${DateTime.now().microsecondsSinceEpoch}_$suffix.$ext';
    await _client.storage.from('gc-story-media').uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(contentType: mimeType, upsert: false),
    );
    return path;
  }

  static Future<void> removeStoryLayerImages(List<String> paths) async {
    if (paths.isEmpty) return;
    final prefix = '$_userId/layers/';
    final safePaths = paths.where((path) => path.startsWith(prefix)).toList(growable: false);
    if (safePaths.isNotEmpty) {
      await _client.storage.from('gc-story-media').remove(safePaths);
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
    final layerPaths = story.overlays
        .where((overlay) => overlay['type'] == 'image' && overlay['mediaPath'] is String)
        .map((overlay) => overlay['mediaPath'] as String)
        .toList(growable: false);
    await _client.storage.from('gc-story-media').remove([story.mediaPath, ...layerPaths]);
  }
}
