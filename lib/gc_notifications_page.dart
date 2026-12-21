import 'dart:async';

import 'package:flutter/material.dart';
import 'gc_backend.dart';
import 'gc_content_notifications_backend.dart';

class _GCNotificationSkeleton extends StatelessWidget {
  const _GCNotificationSkeleton();

  @override
  Widget build(BuildContext context) => ListView.builder(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
    itemCount: 7,
    itemBuilder: (_, _) => Container(
      height: 76,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: const Color(0xFF171625), borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        const CircleAvatar(radius: 22, backgroundColor: Color(0xFF302342)),
        const SizedBox(width: 12),
        Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(height: 10, width: 190, decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(8))),
          const SizedBox(height: 9),
          Container(height: 8, width: 110, decoration: BoxDecoration(color: Colors.white.withValues(alpha: .06), borderRadius: BorderRadius.circular(8))),
        ])),
        const SizedBox(width: 10),
        Container(width: 22, height: 22, decoration: const BoxDecoration(color: Color(0xFF302342), shape: BoxShape.circle)),
      ]),
    ),
  );
}

class GCNotificationsPage extends StatefulWidget {
  const GCNotificationsPage({super.key});

  @override
  State<GCNotificationsPage> createState() => _GCNotificationsPageState();
}

class _GCNotificationsPageState extends State<GCNotificationsPage> {
  List<GCContentNotification> _notifications = const [];
  bool _loading = true;
  bool _markingAll = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final rows = await GCContentNotificationsBackend.fetchLatest();
      if (mounted) setState(() => _notifications = rows);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _markAllRead() async {
    if (_markingAll) return;
    setState(() => _markingAll = true);
    try {
      await GCContentNotificationsBackend.markAllRead();
      if (mounted) {
        setState(() {
          _notifications = _notifications.map((item) => GCContentNotification(
            id: item.id,
            postId: item.postId,
            eventType: item.eventType,
            commentPreview: item.commentPreview,
            createdAt: item.createdAt,
            readAt: item.readAt ?? DateTime.now(),
            username: item.username,
            fullName: item.fullName,
            avatarUrl: item.avatarUrl,
            isReel: item.isReel,
          )).toList(growable: false);
        });
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update notifications: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _markingAll = false);
    }
  }

  Future<void> _openNotification(GCContentNotification item) async {
    if (item.isRead) return;
    try {
      await GCContentNotificationsBackend.markRead(item.id);
      if (mounted) {
        setState(() {
          _notifications = _notifications.map((notification) {
            if (notification.id != item.id) return notification;
            return GCContentNotification(
              id: notification.id,
              postId: notification.postId,
              eventType: notification.eventType,
              commentPreview: notification.commentPreview,
              createdAt: notification.createdAt,
              readAt: DateTime.now(),
              username: notification.username,
              fullName: notification.fullName,
              avatarUrl: notification.avatarUrl,
              isReel: notification.isReel,
            );
          }).toList(growable: false);
        });
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update notification: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = GCBackend.currentUser != null;
    return Scaffold(
      backgroundColor: const Color(0xFF090912),
      appBar: AppBar(
        backgroundColor: const Color(0xFF160D22),
        title: const Text('Notifications', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            tooltip: 'Refresh notifications',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: 'Mark all as read',
            onPressed: !signedIn || _notifications.every((item) => item.isRead) || _markingAll
                ? null
                : _markAllRead,
            icon: _markingAll
                ? const SizedBox(width: 19, height: 19, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.done_all_rounded),
          ),
        ],
      ),
      body: !signedIn
          ? const Center(child: Text('Sign in to view your notifications.', style: TextStyle(color: Colors.white60)))
          : _loading
              ? const _GCNotificationSkeleton()
              : _error != null
                  ? Center(child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.cloud_off_rounded, size: 38, color: Colors.white54),
                        const SizedBox(height: 12),
                        const Text('Could not load notifications', style: TextStyle(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 6),
                        Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54)),
                        const SizedBox(height: 14),
                        FilledButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Try again')),
                      ]),
                    ))
                  : _notifications.isEmpty
                      ? const Center(child: Padding(
                          padding: EdgeInsets.all(28),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Icons.notifications_none_rounded, size: 54, color: Color(0xFFD8B4FE)),
                            SizedBox(height: 14),
                            Text('You’re all caught up', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                            SizedBox(height: 6),
                            Text('Likes and comments on your posts and reels will show up here.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54)),
                          ]),
                        ))
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.separated(
                            padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                            itemCount: _notifications.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final item = _notifications[index];
                              final liked = item.eventType == 'like';
                              final action = liked ? 'liked your' : 'commented on your';
                              final target = item.isReel ? 'reel' : 'post';
                              return Material(
                                color: item.isRead ? const Color(0xFF151421) : const Color(0xFF211A35),
                                borderRadius: BorderRadius.circular(16),
                                child: ListTile(
                                  onTap: () => _openNotification(item),
                                  leading: CircleAvatar(
                                    backgroundColor: const Color(0xFF302342),
                                    backgroundImage: item.avatarUrl == null ? null : NetworkImage(item.avatarUrl!),
                                    child: item.avatarUrl == null ? const Icon(Icons.person_outline) : null,
                                  ),
                                  title: Text('${item.fullName} @${item.username} $action $target',
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                                  subtitle: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      if (!liked && (item.commentPreview ?? '').isNotEmpty)
                                        Text(item.commentPreview!, maxLines: 2, overflow: TextOverflow.ellipsis),
                                      const SizedBox(height: 3),
                                      Text(_timeLabel(item.createdAt), style: const TextStyle(color: Colors.white54, fontSize: 11)),
                                    ],
                                  ),
                                  trailing: Icon(
                                    liked ? Icons.favorite_rounded : Icons.mode_comment_rounded,
                                    color: liked ? const Color(0xFFFF7298) : const Color(0xFFD8B4FE),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
    );
  }

  String _timeLabel(DateTime time) {
    final difference = DateTime.now().difference(time.toLocal());
    if (difference.inMinutes < 1) return 'Just now';
    if (difference.inMinutes < 60) return '${difference.inMinutes}m ago';
    if (difference.inHours < 24) return '${difference.inHours}h ago';
    if (difference.inDays < 7) return '${difference.inDays}d ago';
    final local = time.toLocal();
    return '${local.day}/${local.month}/${local.year}';
  }
}
