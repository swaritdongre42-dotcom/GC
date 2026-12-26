/// Supabase data and media operations for GC posts and reels.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'gc_social_backend.dart';

class GCContentItem {
  final String id;
  final String userId;
  final String contentType;
  final String caption;
  final String? mediaPath;
  final String? mediaMimeType;
  final DateTime createdAt;
  final String username;
  final String fullName;
  final String? avatarUrl;
  final int likeCount;
  final int commentCount;
  final bool likedByMe;
  final bool bookmarkedByMe;

  const GCContentItem({
    required this.id,
    required this.userId,
    required this.contentType,
    required this.caption,
    required this.mediaPath,
    required this.mediaMimeType,
    required this.createdAt,
    required this.username,
    required this.fullName,
    required this.avatarUrl,
    required this.likeCount,
    required this.commentCount,
    required this.likedByMe,
    required this.bookmarkedByMe,
  });

  bool get isReel => contentType == 'reel';

  Map<String, dynamic> toCacheMap() => {
    'id': id,
    'user_id': userId,
    'content_type': contentType,
    'caption': caption,
    'media_path': mediaPath,
    'media_mime_type': mediaMimeType,
    'created_at': createdAt.toIso8601String(),
    'username': username,
    'full_name': fullName,
    'avatar_url': avatarUrl,
    'like_count': likeCount,
    'comment_count': commentCount,
    'liked_by_me': likedByMe,
    'bookmarked_by_me': bookmarkedByMe,
  };

  factory GCContentItem.fromCacheMap(Map<String, dynamic> row) => GCContentItem(
    id: row['id'] as String,
    userId: row['user_id'] as String,
    contentType: row['content_type'] as String,
    caption: row['caption'] as String? ?? '',
    mediaPath: row['media_path'] as String?,
    mediaMimeType: row['media_mime_type'] as String?,
    createdAt: DateTime.parse(row['created_at'] as String),
    username: row['username'] as String? ?? 'user',
    fullName: row['full_name'] as String? ?? 'GC user',
    avatarUrl: row['avatar_url'] as String?,
    likeCount: row['like_count'] as int? ?? 0,
    commentCount: row['comment_count'] as int? ?? 0,
    likedByMe: row['liked_by_me'] as bool? ?? false,
    bookmarkedByMe: row['bookmarked_by_me'] as bool? ?? false,
  );

  factory GCContentItem.fromMap(
    Map<String, dynamic> row, {
    int likeCount = 0,
    int commentCount = 0,
    bool likedByMe = false,
    bool bookmarkedByMe = false,
  }) {
    final profile = Map<String, dynamic>.from(row['profiles'] as Map);
    return GCContentItem(
      id: row['id'] as String,
      userId: row['user_id'] as String,
      contentType: row['content_type'] as String,
      caption: row['caption'] as String? ?? '',
      mediaPath: row['media_path'] as String?,
      mediaMimeType: row['media_mime_type'] as String?,
      createdAt: DateTime.parse(row['created_at'] as String),
      username: profile['username'] as String,
      fullName: profile['full_name'] as String,
      avatarUrl: profile['avatar_url'] as String?,
      likeCount: likeCount,
      commentCount: commentCount,
      likedByMe: likedByMe,
      bookmarkedByMe: bookmarkedByMe,
    );
  }
}

class GCContentComment {
  final String id;
  final String postId;
  final String userId;
  final String body;
  final DateTime createdAt;
  final String username;
  final String fullName;
  final String? avatarUrl;

  const GCContentComment({
    required this.id,
    required this.postId,
    required this.userId,
    required this.body,
    required this.createdAt,
    required this.username,
    required this.fullName,
    required this.avatarUrl,
  });

  factory GCContentComment.fromMap(Map<String, dynamic> row) {
    final profile = Map<String, dynamic>.from(row['profiles'] as Map);
    return GCContentComment(
      id: row['id'] as String,
      postId: row['post_id'] as String,
      userId: row['user_id'] as String,
      body: row['body'] as String,
      createdAt: DateTime.parse(row['created_at'] as String),
      username: profile['username'] as String,
      fullName: profile['full_name'] as String,
      avatarUrl: profile['avatar_url'] as String?,
    );
  }
}

class GCContentBackend {
  GCContentBackend._();

  static SupabaseClient get _client => Supabase.instance.client;

  static String get _userId {
    final id = _client.auth.currentUser?.id;
    if (id == null) throw AuthException('Please sign in to continue.');
    return id;
  }

  static Future<File> _feedCacheFile(String key) async {
    final root = await getApplicationSupportDirectory();
    final directory = Directory('${root.path}/gc_content_cache');
    if (!await directory.exists()) await directory.create(recursive: true);
    final name = base64Url.encode(utf8.encode(key)).replaceAll('=', '');
    return File('${directory.path}/$name.json');
  }

  static Future<void> _saveFeedCache(String key, List<GCContentItem> items) async {
    try {
      final file = await _feedCacheFile(key);
      await file.writeAsString(jsonEncode(items.map((item) => item.toCacheMap()).toList()), flush: true);
    } catch (_) {
      // A cache write must never prevent the live feed from being shown.
    }
  }

  static Future<List<GCContentItem>> _readFeedCache(String key) async {
    final file = await _feedCacheFile(key);
    if (!await file.exists()) throw StateError('No offline feed cache is available yet.');
    final decoded = jsonDecode(await file.readAsString()) as List<dynamic>;
    return decoded.map((row) => GCContentItem.fromCacheMap(Map<String, dynamic>.from(row as Map))).toList(growable: false);
  }

  /// Returns a previously downloaded media file when available. On a cache
  /// miss, downloads it once and keeps it for offline viewing later.
  static Future<File?> existingCachedMediaFile(String path, {required bool reel}) async {
    try {
      final root = await getApplicationSupportDirectory();
      final directory = Directory('${root.path}/gc_media_cache');
      final key = base64Url.encode(utf8.encode('${reel ? 'reel' : 'post'}:$path')).replaceAll('=', '');
      final extension = path.contains('.') ? path.split('.').last.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '') : (reel ? 'mp4' : 'jpg');
      final file = File('${directory.path}/$key.$extension');
      return await file.exists() && await file.length() > 0 ? file : null;
    } catch (_) {
      return null;
    }
  }

  static Future<File?> cachedMediaFile(String path, {required bool reel}) async {
    try {
      final existing = await existingCachedMediaFile(path, reel: reel);
      if (existing != null) return existing;
      final root = await getApplicationSupportDirectory();
      final directory = Directory('${root.path}/gc_media_cache');
      if (!await directory.exists()) await directory.create(recursive: true);
      final key = base64Url.encode(utf8.encode('${reel ? 'reel' : 'post'}:$path')).replaceAll('=', '');
      final extension = path.contains('.') ? path.split('.').last.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '') : (reel ? 'mp4' : 'jpg');
      final file = File('${directory.path}/$key.$extension');
      // Stream the signed media response directly to disk. Avoid buffering
      // entire videos in RAM, especially on lower-memory Android devices.
      final url = await _client.storage
          .from(reel ? 'gc-reel-media' : 'gc-post-media')
          .createSignedUrl(path, 86400);
      final client = HttpClient();
      try {
        final request = await client.getUrl(Uri.parse(url));
        final response = await request.close();
        if (response.statusCode != HttpStatus.ok) {
          throw HttpException('Media download failed: ${response.statusCode}');
        }
        final temporary = File('${file.path}.tmp');
        await response.pipe(temporary.openWrite());
        if (await file.exists()) await file.delete();
        await temporary.rename(file.path);
      } finally {
        client.close(force: true);
      }
      await _trimMediaCache(directory, keep: file);
      return file;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _trimMediaCache(Directory directory, {required File keep}) async {
    try {
      final files = await directory.list().where((entity) => entity is File && !entity.path.endsWith('.tmp')).cast<File>().toList();
      final stats = <File, FileStat>{};
      var total = 0;
      for (final file in files) {
        final stat = await file.stat();
        stats[file] = stat;
        total += stat.size;
      }
      const maximumBytes = 150 * 1024 * 1024;
      if (total <= maximumBytes) return;
      files.sort((a, b) => stats[a]!.modified.compareTo(stats[b]!.modified));
      for (final file in files) {
        if (total <= maximumBytes) break;
        if (file.path == keep.path) continue;
        final size = stats[file]!.size;
        await file.delete();
        total -= size;
      }
    } catch (_) {
      // Cache cleanup is best-effort; never interrupt media playback.
    }
  }

  static Future<List<GCContentItem>> fetchFeed({
    String? contentType,
    String? profileId,
    int offset = 0,
    int limit = 20,
    List<String>? postIds,
    List<String>? authorIds,
    String? searchQuery,
  }) async {
    final userId = _client.auth.currentUser?.id ?? 'signed-out';
    final sortedAuthorIds = authorIds == null ? null : (List<String>.from(authorIds)..sort());
    final normalizedSearch = searchQuery?.trim().replaceAll('%', ' ').replaceAll('_', ' ').trim();
    final cacheKey = 'feed:$userId:${contentType ?? 'all'}:${profileId ?? 'all'}:$offset:$limit:${postIds?.join(',') ?? 'all'}:${sortedAuthorIds?.join(',') ?? 'all'}:${normalizedSearch ?? ''}';
    try {
      var query = _client.from('gc_content_posts').select(
        '*, profiles!gc_content_posts_user_id_fkey(id,username,full_name,avatar_url)',
      );
      if (contentType != null && contentType != 'all') query = query.eq('content_type', contentType);
      if (profileId != null) query = query.eq('user_id', profileId);
      if (normalizedSearch != null && normalizedSearch.length >= 2) {
        query = query.ilike('caption', '%$normalizedSearch%');
      }
      if (authorIds != null) {
        if (authorIds.isEmpty) {
          await _saveFeedCache(cacheKey, const []);
          return const [];
        }
        query = query.inFilter('user_id', authorIds);
      }
      if (postIds != null) {
        if (postIds.isEmpty) return const [];
        query = query.inFilter('id', postIds);
      }
      var rows = await query
          .order('created_at', ascending: false)
          .range(offset, offset + limit - 1);
      if (profileId == null && rows.isNotEmpty) {
        try {
          final mutedIds = await GCSocialBackend.fetchMutedUserIds();
          if (mutedIds.isNotEmpty) {
            rows = rows.where((row) => !mutedIds.contains(row['user_id'] as String)).toList();
          }
        } catch (_) {
          // The feed should remain available if mute preferences cannot refresh.
        }
      }
      if (rows.isEmpty) {
        await _saveFeedCache(cacheKey, const []);
        return const [];
      }

      final ids = rows.map((row) => row['id'] as String).toList();
      final results = await Future.wait([
        _client.from('gc_content_likes').select('post_id,user_id').inFilter('post_id', ids),
        _client.from('gc_content_comments').select('post_id').inFilter('post_id', ids),
        _client.from('gc_content_bookmarks').select('post_id').eq('user_id', _userId).inFilter('post_id', ids),
      ]);
      final likeRows = results[0] as List;
      final commentRows = results[1] as List;
      final bookmarkRows = results[2] as List;
      final likeCounts = <String, int>{};
      final commentCounts = <String, int>{};
      final liked = <String>{};
      final bookmarked = bookmarkRows.map((row) => row['post_id'] as String).toSet();
      for (final row in likeRows) {
        final id = row['post_id'] as String;
        likeCounts[id] = (likeCounts[id] ?? 0) + 1;
        if (row['user_id'] == userId) liked.add(id);
      }
      for (final row in commentRows) {
        final id = row['post_id'] as String;
        commentCounts[id] = (commentCounts[id] ?? 0) + 1;
      }
      final items = rows.map((row) {
        final id = row['id'] as String;
        return GCContentItem.fromMap(
          Map<String, dynamic>.from(row),
          likeCount: likeCounts[id] ?? 0,
          commentCount: commentCounts[id] ?? 0,
          likedByMe: liked.contains(id),
          bookmarkedByMe: bookmarked.contains(id),
        );
      }).toList(growable: false);
      await _saveFeedCache(cacheKey, items);
      return items;
    } catch (_) {
      // Feed metadata remains readable without a connection once it has been
      // opened successfully at least once.
      return _readFeedCache(cacheKey);
    }
  }

  static Future<String> uploadMedia({
    required Uint8List bytes,
    required String extension,
    required String mimeType,
    required bool reel,
  }) async {
    final userId = _userId;
    final maxBytes = reel ? 50 * 1024 * 1024 : 25 * 1024 * 1024;
    if (bytes.isEmpty || bytes.length > maxBytes) {
      throw ArgumentError(reel
          ? 'Choose a video smaller than 50 MB.'
          : 'Choose an image smaller than 25 MB.');
    }
    final allowed = reel
        ? const {'video/mp4', 'video/webm', 'video/quicktime'}
        : const {'image/jpeg', 'image/png', 'image/webp', 'image/gif'};
    if (!allowed.contains(mimeType)) {
      throw ArgumentError('This media format is not supported.');
    }
    final suffix = Random.secure().nextInt(1 << 32).toRadixString(16);
    final ext = extension.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final path = '$userId/${DateTime.now().microsecondsSinceEpoch}_$suffix.$ext';
    await _client.storage.from(reel ? 'gc-reel-media' : 'gc-post-media').uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(contentType: mimeType, upsert: false),
    );
    return path;
  }

  static Future<GCContentItem> createContent({
    required String contentType,
    required String caption,
    Uint8List? mediaBytes,
    String? extension,
    String? mimeType,
  }) async {
    if (contentType != 'post' && contentType != 'reel') {
      throw ArgumentError('Choose a post or reel.');
    }
    final text = caption.trim();
    if (text.length > 2200) throw ArgumentError('Captions can be up to 2,200 characters.');
    if (contentType == 'reel' && mediaBytes == null) {
      throw ArgumentError('Choose a video for your reel.');
    }
    String? path;
    if (mediaBytes != null) {
      if (extension == null || mimeType == null) {
        throw ArgumentError('Media details are missing.');
      }
      path = await uploadMedia(
        bytes: mediaBytes,
        extension: extension,
        mimeType: mimeType,
        reel: contentType == 'reel',
      );
    }
    try {
      final row = await _client.from('gc_content_posts').insert({
        'user_id': _userId,
        'content_type': contentType,
        'caption': text,
        'media_path': path,
        'media_mime_type': mimeType,
      }).select('*, profiles!gc_content_posts_user_id_fkey(id,username,full_name,avatar_url)').single();
      return GCContentItem.fromMap(Map<String, dynamic>.from(row));
    } catch (error) {
      // A mobile connection can drop after Supabase commits the insert but
      // before the response reaches the device. Reconcile before reporting
      // failure or deleting the uploaded media.
      try {
        var verify = _client.from('gc_content_posts').select(
          '*, profiles!gc_content_posts_user_id_fkey(id,username,full_name,avatar_url)',
        ).eq('user_id', _userId).eq('content_type', contentType).eq('caption', text);
        if (path == null) {
          verify = verify.isFilter('media_path', null);
        } else {
          verify = verify.eq('media_path', path);
        }
        final matches = await verify.order('created_at', ascending: false).limit(1);
        if (matches.isNotEmpty) {
          return GCContentItem.fromMap(Map<String, dynamic>.from(matches.first));
        }
      } catch (_) {
        // Keep the original failure if the verification request also fails.
      }
      if (path != null) {
        try {
          await _client.storage.from(contentType == 'reel' ? 'gc-reel-media' : 'gc-post-media').remove([path]);
        } catch (_) {}
      }
      rethrow;
    }
  }

  static Future<List<GCContentItem>> fetchSavedPosts() async {
    final rows = await _client.from('gc_content_bookmarks')
        .select('post_id')
        .eq('user_id', _userId)
        .order('created_at', ascending: false);
    final ids = rows.map((row) => row['post_id'] as String).toList();
    return fetchFeed(postIds: ids);
  }

  static Future<String> createMediaUrl(String path, {required bool reel}) {
    return _client.storage.from(reel ? 'gc-reel-media' : 'gc-post-media').createSignedUrl(path, 86400);
  }

  static Future<void> toggleLike(String postId, {required bool liked}) async {
    if (liked) {
      await _client.from('gc_content_likes').delete().eq('post_id', postId).eq('user_id', _userId);
    } else {
      await _client.from('gc_content_likes').insert({'post_id': postId, 'user_id': _userId});
    }
  }

  static Future<void> toggleBookmark(String postId, {required bool bookmarked}) async {
    if (bookmarked) {
      await _client.from('gc_content_bookmarks').delete().eq('post_id', postId).eq('user_id', _userId);
    } else {
      await _client.from('gc_content_bookmarks').insert({'post_id': postId, 'user_id': _userId});
    }
  }

  static Future<Map<String, int>> fetchProfilePinnedPostPositions(String profileId) async {
    final rows = await _client.from('gc_profile_pinned_posts')
        .select('post_id,position')
        .eq('owner_id', profileId)
        .order('position');
    return {
      for (final row in rows)
        row['post_id'] as String: (row['position'] as num).toInt(),
    };
  }

  static Future<void> pinProfilePost(String postId) async {
    final userId = _userId;
    final existing = await _client.from('gc_profile_pinned_posts')
        .select('post_id,position')
        .eq('owner_id', userId)
        .order('position');
    if (existing.any((row) => row['post_id'] == postId)) return;
    if (existing.length >= 3) {
      throw StateError('You can pin up to three posts or reels. Unpin one first.');
    }
    final used = existing.map((row) => (row['position'] as num).toInt()).toSet();
    final available = [0, 1, 2].firstWhere((position) => !used.contains(position));
    await _client.from('gc_profile_pinned_posts').insert({
      'owner_id': userId,
      'post_id': postId,
      'position': available,
    });
  }

  static Future<void> unpinProfilePost(String postId) async {
    await _client.from('gc_profile_pinned_posts')
        .delete()
        .eq('owner_id', _userId)
        .eq('post_id', postId);
  }

  static Future<List<GCContentComment>> fetchComments(String postId) async {
    final rows = await _client.from('gc_content_comments').select(
      'id,post_id,user_id,body,created_at,profiles!gc_content_comments_user_id_fkey(username,full_name,avatar_url)',
    ).eq('post_id', postId).order('created_at', ascending: true).limit(100);
    return rows.map(GCContentComment.fromMap).toList(growable: false);
  }

  static Future<void> addComment(String postId, String body) async {
    final text = body.trim();
    if (text.isEmpty || text.length > 1000) {
      throw ArgumentError('Comments must contain 1–1,000 characters.');
    }
    await _client.from('gc_content_comments').insert({
      'post_id': postId,
      'user_id': _userId,
      'body': text,
    });
  }

  static Future<void> deleteContent(GCContentItem item) async {
    await _client.from('gc_content_posts').delete().eq('id', item.id).eq('user_id', _userId);
    if (item.mediaPath != null) {
      await _client.storage.from(item.isReel ? 'gc-reel-media' : 'gc-post-media').remove([item.mediaPath!]);
    }
  }
}
