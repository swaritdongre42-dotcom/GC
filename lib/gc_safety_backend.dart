/// Submission-only reporting backend for GC accounts and content.
library;

import 'package:supabase_flutter/supabase_flutter.dart';

class GCSafetyBackend {
  GCSafetyBackend._();

  static SupabaseClient get _client => Supabase.instance.client;

  static String get _userId {
    final id = _client.auth.currentUser?.id;
    if (id == null) throw AuthException('Please sign in to continue.');
    return id;
  }

  static const allowedReasons = {
    'spam',
    'harassment',
    'impersonation',
    'inappropriate_content',
    'other',
  };

  static Future<void> submitReport({
    String? targetUserId,
    String? postId,
    String? storyId,
    required String reason,
    String details = '',
  }) async {
    if (targetUserId == null && postId == null && storyId == null) {
      throw ArgumentError('Choose an account or piece of content to report.');
    }
    if (targetUserId == _userId) {
      throw ArgumentError('You cannot report your own account.');
    }
    if (!allowedReasons.contains(reason)) {
      throw ArgumentError('Choose a valid report reason.');
    }
    final note = details.trim();
    if (note.length > 1000) {
      throw ArgumentError('Additional details can be up to 1,000 characters.');
    }

    await _client.from('gc_content_reports').insert({
      'reporter_id': _userId,
      'target_user_id': targetUserId,
      'post_id': postId,
      'story_id': storyId,
      'reason': reason,
      'details': note,
    });
  }
}
