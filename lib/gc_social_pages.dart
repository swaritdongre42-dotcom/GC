import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';

import 'gc_backend.dart';
import 'gc_profile.dart';
import 'gc_social_backend.dart';
import 'gc_social_models.dart';
import 'gc_image_editor.dart';
import 'gc_media_picker.dart';

String _safeSocialText(String? value) {
  if (value == null || value.isEmpty) return '';
  final units = value.codeUnits;
  final output = StringBuffer();
  for (var i = 0; i < units.length; i++) {
    final unit = units[i];
    if (unit >= 0xD800 && unit <= 0xDBFF) {
      if (i + 1 < units.length && units[i + 1] >= 0xDC00 && units[i + 1] <= 0xDFFF) {
        output.writeCharCode(unit);
        output.writeCharCode(units[++i]);
      } else {
        output.write('\uFFFD');
      }
    } else if (unit >= 0xDC00 && unit <= 0xDFFF) {
      output.write('\uFFFD');
    } else {
      output.writeCharCode(unit);
    }
  }
  return output.toString();
}


class GCFriendsCount extends StatelessWidget {
  final String userId;
  final bool expanded;
  final VoidCallback? onTap;
  const GCFriendsCount({super.key, required this.userId, this.expanded = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final content = FutureBuilder<int>(
      future: GCSocialBackend.fetchFriendCount(userId),
      builder: (context, snapshot) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(snapshot.hasData ? snapshot.data.toString() : '—',
                  style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
              const SizedBox(height: 3),
              const Text('Friends', style: TextStyle(color: Colors.white54, fontSize: 11)),
            ],
          ),
        ),
      ),
    );
    // Keep this widget's layout parent-neutral. Callers may place it inside
    // Padding or other wrappers, so Expanded must be applied by the Row owner.
    return content;
  }
}

class GCFriendActions extends StatefulWidget {
  final GCProfile profile;
  final ValueChanged<GCProfile>? onOpenProfile;
  const GCFriendActions({super.key, required this.profile, this.onOpenProfile});
  @override
  State<GCFriendActions> createState() => _GCFriendActionsState();
}
class _GCFriendActionsState extends State<GCFriendActions> {
  Map<String, dynamic>? relationship;
  bool loading = true, busy = false, blockedByMe = false, blockedEitherWay = false;
  String? error;

  @override
  void initState() { super.initState(); refresh(); }

  Future<void> refresh() async {
    try {
      if (!GCBackend.isReady) throw StateError('Backend is not initialized.');
      final values = await Future.wait<Object?>([
        GCSocialBackend.fetchRelationship(widget.profile.id),
        GCSocialBackend.isBlockedByMe(widget.profile.id),
        GCSocialBackend.isBlockedBetween(widget.profile.id),
      ]);
      if (!mounted) return;
      setState(() {
        relationship = values[0] as Map<String, dynamic>?;
        blockedByMe = values[1] as bool;
        blockedEitherWay = values[2] as bool;
        loading = false;
        error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { loading = false; error = 'Could not load relationship: $e'; });
    }
  }

  Future<void> act(Future<void> Function() action) async {
    setState(() { busy = true; error = null; });
    try {
      await action();
      await refresh();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _confirmUnfriend() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1B1929),
        title: Text('Unfriend ${widget.profile.fullName}?'),
        content: const Text(
          'You will no longer be friends. You can send a new friend request later.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF9C435A)),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Unfriend'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await act(() => GCSocialBackend.unfriend(widget.profile.id));
    }
  }

  Future<void> _openMessage() async {
    final navigator = Navigator.of(context);
    await act(() async {
      final conversation = await GCSocialBackend.getOrCreateDirectConversation(widget.profile.id);
      if (!mounted) return;
      await navigator.push(
        MaterialPageRoute(
          builder: (_) => GCConversationPage(
            conversation: conversation,
            otherPerson: widget.profile,
            onOpenProfile: widget.onOpenProfile ?? (_) {},
          ),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFD8B4FE)),
      );
    }

    final row = relationship;
    final status = row?['status'] as String?;
    final currentId = GCBackend.currentUser?.id;
    final isIncoming = status == 'pending' && row?['receiver_id'] == currentId;
    final isOutgoing = status == 'pending' && row?['sender_id'] == currentId;

    Widget actionButton(String label, VoidCallback callback, {bool primary = false}) {
      return Expanded(
        child: SizedBox(
          height: 48,
          child: primary
              ? FilledButton(
                  onPressed: busy ? null : callback,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF8B5CF6),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                )
              : OutlinedButton(
                  onPressed: busy ? null : callback,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFD8B4FE),
                    side: const BorderSide(color: Color(0xFFD8B4FE), width: 1.1),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
        ),
      );
    }

    if (blockedEitherWay) {
      return Column(
        children: [
          Text(
            blockedByMe ? 'You blocked this account.' : 'This account is unavailable.',
            style: const TextStyle(color: Colors.white70),
          ),
          if (blockedByMe)
            TextButton(
              onPressed: busy ? null : () => act(() => GCSocialBackend.unblockUser(widget.profile.id)),
              child: const Text('Unblock account'),
            ),
          if (error != null) Text(error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
        ],
      );
    }

    Widget relationshipButton() {
      if (status == 'accepted') {
        return actionButton('Unfriend', _confirmUnfriend);
      }
      if (isIncoming) {
        return actionButton(
          'Accept request',
          () => act(() => GCSocialBackend.respondToFriendRequest(
            requestId: row!['id'] as String,
            accept: true,
          )),
        );
      }
      if (isOutgoing) {
        return actionButton(
          'Cancel request',
          () => act(() => GCSocialBackend.cancelFriendRequest(row!['id'] as String)),
        );
      }
      return actionButton(
        'Add friend',
        () => act(() => GCSocialBackend.sendFriendRequest(widget.profile.id)),
        primary: true,
      );
    }

    return Column(
      children: [
        Row(
          children: [
            if (status == 'accepted') ...[
              actionButton('Message', _openMessage, primary: true),
              const SizedBox(width: 10),
            ],
            relationshipButton(),
          ],
        ),
        if (busy) const Padding(
          padding: EdgeInsets.only(top: 10),
          child: LinearProgressIndicator(minHeight: 2),
        ),
        if (error != null) Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(error!, textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
        ),
      ],
    );
  }
}

class GCFriendRequestsPage extends StatefulWidget {
  const GCFriendRequestsPage({super.key});

  @override
  State<GCFriendRequestsPage> createState() => _GCFriendRequestsPageState();
}

class _GCFriendRequestsPageState extends State<GCFriendRequestsPage> {
  late Future<List<GCFriendRequest>> incoming;
  late Future<List<GCFriendRequest>> outgoing;

  @override
  void initState() {
    super.initState();
    reload();
  }

  void reload() {
    incoming = GCSocialBackend.fetchIncomingRequests();
    outgoing = GCSocialBackend.fetchOutgoingRequests();
  }

  Future<void> refresh() async {
    setState(reload);
    await Future.wait([incoming, outgoing]);
  }

  Future<GCProfile?> profileFor(String id) => GCBackend.fetchProfile(id);

  Future<void> respond(GCFriendRequest request, bool accept) async {
    try {
      await GCSocialBackend.respondToFriendRequest(requestId: request.id, accept: accept);
      await refresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update friend request: $e')),
      );
    }
  }

  Widget requestList(List<GCFriendRequest> requests, {required bool received}) {
    if (requests.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Text(received ? 'No incoming requests.' : 'No outgoing requests.',
            style: const TextStyle(color: Colors.white54)),
      );
    }
    return Column(
      children: requests.map((request) {
        final userId = received ? request.senderId : request.receiverId;
        return FutureBuilder<GCProfile?>(
          future: profileFor(userId),
          builder: (context, snapshot) {
            final person = snapshot.data;
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundImage: person?.avatarUrl == null ? null : NetworkImage(person!.avatarUrl!),
                child: person?.avatarUrl == null ? const Icon(Icons.person_outline) : null,
              ),
              title: Text(_safeSocialText(person?.fullName ?? (snapshot.hasError ? 'Profile unavailable' : 'Loading profile…'))),
              subtitle: Text(_safeSocialText(person?.handle)),
              trailing: received
                  ? Wrap(
                      spacing: 4,
                      children: [
                        IconButton(
                          tooltip: 'Accept request',
                          onPressed: snapshot.hasData ? () => respond(request, true) : null,
                          icon: const Icon(Icons.check_circle_outline, color: Color(0xFFD8B4FE)),
                        ),
                        IconButton(
                          tooltip: 'Decline request',
                          onPressed: snapshot.hasData ? () => respond(request, false) : null,
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    )
                  : IconButton(
                      tooltip: 'Cancel request',
                      onPressed: () async {
                        try {
                          await GCSocialBackend.cancelFriendRequest(request.id);
                          await refresh();
                        } catch (e) {
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Could not cancel request: $e')),
                          );
                        }
                      },
                      icon: const Icon(Icons.close_rounded),
                    ),
            );
          },
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090912),
      appBar: AppBar(
        backgroundColor: const Color(0xFF090912),
        title: const Text('Friend requests'),
      ),
      body: RefreshIndicator(
        onRefresh: refresh,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            const Text('Received', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
            FutureBuilder<List<GCFriendRequest>>(
              future: incoming,
              builder: (context, snapshot) => snapshot.hasError
                  ? Text('Could not load incoming requests: ${snapshot.error}', style: const TextStyle(color: Colors.redAccent, fontSize: 12))
                  : requestList(snapshot.data ?? const [], received: true),
            ),
            const SizedBox(height: 28),
            const Text('Sent', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
            FutureBuilder<List<GCFriendRequest>>(
              future: outgoing,
              builder: (context, snapshot) => snapshot.hasError
                  ? Text('Could not load outgoing requests: ${snapshot.error}', style: const TextStyle(color: Colors.redAccent, fontSize: 12))
                  : requestList(snapshot.data ?? const [], received: false),
            ),
          ],
        ),
      ),
    );
  }
}


class GCChatsPage extends StatefulWidget {
  final String currentUserId;
  final VoidCallback onOpenSearch;
  final ValueChanged<GCProfile> onOpenProfile;
  const GCChatsPage({super.key, required this.currentUserId, required this.onOpenSearch, required this.onOpenProfile});

  @override
  State<GCChatsPage> createState() => _GCChatsPageState();
}

class _GCChatsPageState extends State<GCChatsPage> {
  late Future<List<GCConversation>> conversations;
  RealtimeChannel? inboxChannel;
  String? _activeConversationId;

  @override
  void initState() {
    super.initState();
    conversations = GCBackend.isReady
        ? GCSocialBackend.fetchConversations()
        : Future.value(<GCConversation>[]);
    if (GCBackend.isReady) {
      inboxChannel = GCSocialBackend.watchInboxMessages((message) {
        if (!mounted) return;
        unawaited(reload());
        final senderId = message['sender_id'] as String?;
        final conversationId = message['conversation_id'] as String?;
        if (senderId != null &&
            senderId != widget.currentUserId &&
            conversationId != null &&
            conversationId != _activeConversationId) {
          unawaited(_showMissedMessage(message));
        }
      });
    }
  }

  Future<void> _showMissedMessage(Map<String, dynamic> message) async {
    final senderId = message['sender_id'] as String?;
    if (senderId == null) return;
    GCProfile? sender;
    try {
      sender = await GCBackend.fetchProfile(senderId);
    } catch (_) {
      // The notification still appears with a neutral sender label.
    }
    if (!mounted || message['conversation_id'] == _activeConversationId) return;
    final name = sender?.fullName ?? 'Someone';
    final type = message['message_type'] as String? ?? 'text';
    final body = (message['body'] as String?)?.trim();
    final preview = switch (type) {
      'image' => 'Sent a photo',
      'gif' => 'Sent a GIF',
      'video' => 'Sent a video',
      _ => body == null || body.isEmpty ? 'Sent you a message' : body,
    };
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF252038),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Missed message from $name',
                style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.white)),
            const SizedBox(height: 3),
            Text(preview, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white70)),
          ],
        ),
      ),
    );
  }

  Future<void> reload() async {
    if (!mounted) return;
    setState(() => conversations = GCBackend.isReady
        ? GCSocialBackend.fetchConversations()
        : Future.value(<GCConversation>[]));
    await conversations;
  }

  @override
  void dispose() {
    final channel = inboxChannel;
    if (channel != null) unawaited(GCSocialBackend.stopWatchingInbox(channel));
    super.dispose();
  }

  Future<void> _openConversation(GCConversation conversation, GCProfile person) async {
    setState(() => _activeConversationId = conversation.id);
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => GCConversationPage(
          conversation: conversation,
          otherPerson: person,
          onOpenProfile: widget.onOpenProfile,
        ),
      ),
    );
    if (mounted) setState(() => _activeConversationId = null);
    if (mounted) unawaited(reload());
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 12, 14),
            child: Row(
              children: [
                const Expanded(child: Text('Messages', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800))),
                IconButton(
                  tooltip: 'Find a friend to message',
                  onPressed: widget.onOpenSearch,
                  icon: const Icon(Icons.edit_square, color: Color(0xFFD8B4FE)),
                ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: reload,
              child: FutureBuilder<List<GCConversation>>(
                future: conversations,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator(color: Color(0xFFD8B4FE)));
                  }
                  if (snapshot.hasError) {
                    return ListView(children: const [
                      SizedBox(height: 120),
                      Center(child: Text('Could not load conversations. Pull to retry.', style: TextStyle(color: Colors.white54))),
                    ]);
                  }
                  final items = snapshot.data ?? const [];
                  if (items.isEmpty) {
                    return ListView(children: const [
                      SizedBox(height: 120),
                      Center(child: Icon(Icons.forum_outlined, size: 48, color: Color(0xFFD8B4FE))),
                      SizedBox(height: 14),
                      Center(child: Text('No conversations yet', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
                      Padding(
                        padding: EdgeInsets.all(24),
                        child: Text("Search for a friend's GC ID or username to open their profile and start a message. A chat appears here after your first message is sent.", textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, height: 1.5)),
                      ),
                    ]);
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const Divider(height: 1, color: Colors.white10),
                    itemBuilder: (context, index) {
                      final conversation = items[index];
                      final otherId = conversation.otherUserId(widget.currentUserId);
                      return FutureBuilder<GCProfile?>(
                        future: GCBackend.fetchProfile(otherId),
                        builder: (context, personSnapshot) {
                          final person = personSnapshot.data;
                          return Container(
                            margin: const EdgeInsets.symmetric(vertical: 6),
                            child: Material(
                              color: const Color(0xFF171625),
                              borderRadius: BorderRadius.circular(18),
                              clipBehavior: Clip.antiAlias,
                              child: Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(color: Colors.white.withValues(alpha: .045)),
                                ),
                                child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                              leading: CircleAvatar(
                                radius: 24,
                                backgroundColor: const Color(0xFF29223B),
                                backgroundImage: person?.avatarUrl == null ? null : NetworkImage(person!.avatarUrl!),
                                child: person?.avatarUrl == null
                                    ? const Icon(Icons.person_outline, color: Color(0xFFD8B4FE))
                                    : null,
                              ),
                              title: Text(person?.fullName ?? 'Loading…', style: const TextStyle(fontWeight: FontWeight.w700)),
                              subtitle: Text(
                                conversation.lastMessagePreview ?? person?.handle ?? ' ',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white60),
                              ),
                              trailing: const Icon(Icons.chevron_right, color: Colors.white38),
                              onTap: person == null ? null : () => _openConversation(conversation, person),
                                ),
                              ),
                            ),
                          );
                        },
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}


class _GCChatPalette {
  final Color background;
  final Color outgoing;
  final Color incoming;
  final Color accent;
  const _GCChatPalette({
    required this.background,
    required this.outgoing,
    required this.incoming,
    required this.accent,
  });
}

const Map<String, _GCChatPalette> _gcChatPalettes = {
  'default': _GCChatPalette(background: Color(0xFF090912), outgoing: Color(0xFF6038A8), incoming: Color(0xFF201E30), accent: Color(0xFFD8B4FE)),
  'violet': _GCChatPalette(background: Color(0xFF100B1C), outgoing: Color(0xFF7545C6), incoming: Color(0xFF271B3D), accent: Color(0xFFD8B4FE)),
  'midnight': _GCChatPalette(background: Color(0xFF050B14), outgoing: Color(0xFF245C8A), incoming: Color(0xFF141D2C), accent: Color(0xFF8DD8FF)),
  'rose': _GCChatPalette(background: Color(0xFF160C15), outgoing: Color(0xFF9C477B), incoming: Color(0xFF2C1B2A), accent: Color(0xFFFFB5D5)),
  'ocean': _GCChatPalette(background: Color(0xFF061521), outgoing: Color(0xFF167E9C), incoming: Color(0xFF112A38), accent: Color(0xFF8BE3F2)),
  'emerald': _GCChatPalette(background: Color(0xFF071711), outgoing: Color(0xFF247A5A), incoming: Color(0xFF14291F), accent: Color(0xFF9BE7BE)),
  'sunset': _GCChatPalette(background: Color(0xFF1C100D), outgoing: Color(0xFFC45B37), incoming: Color(0xFF322019), accent: Color(0xFFFFC09C)),
  'mono': _GCChatPalette(background: Color(0xFF101010), outgoing: Color(0xFF424242), incoming: Color(0xFF262626), accent: Color(0xFFE5E5E5)),
  'cyber': _GCChatPalette(background: Color(0xFF080D1D), outgoing: Color(0xFF2563EB), incoming: Color(0xFF14213D), accent: Color(0xFF9AB8FF)),
};

String _gcChatThemeLabel(String value) => switch (value) {
  'midnight' => 'Midnight',
  'ocean' => 'Ocean',
  'emerald' => 'Emerald',
  'sunset' => 'Sunset',
  'mono' => 'Monochrome',
  'cyber' => 'Cyber',
  'violet' => 'Violet',
  'rose' => 'Rose',
  _ => 'Classic',
};

class GCConversationPage extends StatefulWidget {
  final GCConversation conversation;
  final GCProfile otherPerson;
  final ValueChanged<GCProfile> onOpenProfile;
  const GCConversationPage({super.key, required this.conversation, required this.otherPerson, required this.onOpenProfile});

  @override
  State<GCConversationPage> createState() => _GCConversationPageState();
}

class _GCConversationPageState extends State<GCConversationPage> {
  final controller = TextEditingController();
  bool sending = false;
  String? errorText;
  String? nickname;
  String chatTheme = 'default';
  String? sharedBackgroundPath;
  String? sharedBackgroundUrl;
  late final TextEditingController nicknameController;
  bool detailsExpanded = false;
  late Stream<List<Map<String, dynamic>>> messages;
  StreamSubscription<List<Map<String, dynamic>>>? themeSubscription;
  StreamSubscription<List<Map<String, dynamic>>>? pinnedSubscription;
  final Set<String> pinnedMessageIds = {};
  Map<String, Map<String, int>> messageReactionCounts = {};
  Map<String, String> myMessageReactions = {};
  String _reactionSignature = '';
  String? replyingToId;
  String? replyingToPreview;
  bool savingMessageAction = false;
  RealtimeChannel? typingChannel;
  Timer? typingStopTimer;
  Timer? otherTypingTimer;
  bool isTyping = false;
  bool otherTyping = false;

  @override
  void initState() {
    super.initState();
    nicknameController = TextEditingController();
    messages = GCSocialBackend.watchMessages(widget.conversation.id);
    pinnedSubscription = GCSocialBackend.watchPinnedMessages(widget.conversation.id).listen(
      (rows) {
        if (!mounted) return;
        setState(() {
          pinnedMessageIds
            ..clear()
            ..addAll(rows.map((row) => row['message_id'] as String));
        });
      },
      onError: (_) {},
    );
    typingChannel = GCSocialBackend.watchTyping(
      widget.conversation.id,
      _onOtherTypingChanged,
    );
    _loadPreferences();
    _watchSharedTheme();
  }

  Future<void> _refreshMessages() async {
    if (!mounted) return;
    setState(() {
      messages = GCSocialBackend.watchMessages(widget.conversation.id);
    });
    // Let StreamBuilder attach to the new Supabase stream before completing
    // the refresh gesture.
    await Future<void>.delayed(const Duration(milliseconds: 450));
  }

  void _onOtherTypingChanged(bool typing) {
    if (!mounted) return;
    otherTypingTimer?.cancel();
    if (typing) {
      setState(() => otherTyping = true);
      otherTypingTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => otherTyping = false);
      });
    } else if (otherTyping) {
      setState(() => otherTyping = false);
    }
  }

  void _onComposerChanged(String value) {
    if (value.trim().isEmpty) {
      _stopTyping();
      return;
    }
    typingStopTimer?.cancel();
    if (!isTyping) {
      isTyping = true;
      _broadcastTyping(true);
    }
    typingStopTimer = Timer(const Duration(seconds: 2), _stopTyping);
  }

  void _broadcastTyping(bool typing) {
    final channel = typingChannel;
    if (channel == null) return;
    unawaited(
      GCSocialBackend.sendTyping(channel, typing).catchError((Object _) {}),
    );
  }

  void _stopTyping() {
    typingStopTimer?.cancel();
    typingStopTimer = null;
    if (!isTyping) return;
    isTyping = false;
    _broadcastTyping(false);
  }

  void _watchSharedTheme() {
    themeSubscription = GCSocialBackend.watchSharedChatTheme(widget.conversation.id).listen(
      (rows) async {
        if (!mounted) return;
        if (rows.isEmpty) {
          setState(() { chatTheme = 'default'; sharedBackgroundPath = null; sharedBackgroundUrl = null; });
          return;
        }
        final values = rows.first;
        final path = values['background_path'] as String?;
        try {
          final url = path == null ? null : await GCSocialBackend.createSharedChatBackgroundUrl(path);
          if (!mounted) return;
          setState(() {
            chatTheme = values['preset'] as String? ?? 'default';
            sharedBackgroundPath = path;
            sharedBackgroundUrl = url;
          });
        } catch (_) { }
      },
      onError: (_) {},
    );
  }

  Future<void> _loadPreferences() async {
    try {
      final values = await GCSocialBackend.fetchConversationPreferences(widget.conversation.id);
      if (!mounted || values == null) return;
      final savedNickname = values['nickname'] as String?;
      nicknameController.text = savedNickname ?? '';
      setState(() {
        nickname = savedNickname;
      });
    } catch (_) {
      // Chat remains usable if preferences are temporarily unavailable.
    }
  }

  Future<void> _saveNickname(String value) async {
    await GCSocialBackend.saveConversationPreferences(
      conversationId: widget.conversation.id,
      nickname: value,
    );
    if (mounted) {
      final cleaned = value.trim().isEmpty ? null : value.trim();
      nicknameController.text = cleaned ?? '';
      setState(() => nickname = cleaned);
    }
  }

  Future<void> _saveTheme(String value) async {
    await GCSocialBackend.saveSharedChatTheme(
      conversationId: widget.conversation.id,
      preset: value,
      backgroundPath: sharedBackgroundPath,
    );
    if (mounted) setState(() => chatTheme = value);
  }

  Future<void> _pickSharedBackground() async {
    final picked = await Navigator.of(context).push<List<GCMediaSelection>>(
      MaterialPageRoute(builder: (_) => const GCMediaPickerPage(
        kind: GCMediaPickerKind.images,
        maxSelection: 1,
        title: 'Choose chat background',
      )),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    final sourceBytes = await picked.first.file.readAsBytes();
    if (!mounted) return;
    final editedBytes = await Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(builder: (_) => GCImageEditorPage(
        bytes: sourceBytes, aspectRatio: 16 / 9, title: 'Edit chat background',
      )),
    );
    if (editedBytes == null || !mounted) return;
    setState(() { sending = true; errorText = null; });
    try {
      const extension = 'jpg';
      final path = await GCSocialBackend.uploadSharedChatBackground(
        conversationId: widget.conversation.id,
        bytes: editedBytes,
        extension: extension,
      );
      await GCSocialBackend.saveSharedChatTheme(
        conversationId: widget.conversation.id,
        preset: chatTheme,
        backgroundPath: path,
      );
      final url = await GCSocialBackend.createSharedChatBackgroundUrl(path);
      if (mounted) setState(() { sharedBackgroundPath = path; sharedBackgroundUrl = url; });
    } catch (e) {
      if (mounted) setState(() => errorText = 'Could not save shared chat background: $e');
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  _GCChatPalette get _palette =>
      _gcChatPalettes[chatTheme] ?? _gcChatPalettes['default']!;

  Color get _backgroundColor => _palette.background;
  Color get _outgoingColor => _palette.outgoing;
  Color get _incomingColor => _palette.incoming;
  Color get _accentColor => _palette.accent;

  String _messageTime(DateTime value) {
    final local = value.toLocal();
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$minute $period';
  }

  void _syncMessageReactions(List<Map<String, dynamic>> rows) {
    final signature = rows.map((row) =>
      '${row['id']}:${row['reaction_revision'] ?? 0}'
    ).join('|');
    if (signature == _reactionSignature) return;
    _reactionSignature = signature;
    final ids = rows.map((row) => row['id'] as String).toList(growable: false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_loadMessageReactions(ids));
    });
  }

  Future<void> _loadMessageReactions(List<String> messageIds) async {
    try {
      final rows = await GCSocialBackend.fetchMessageReactions(messageIds);
      final counts = <String, Map<String, int>>{};
      final mine = <String, String>{};
      for (final row in rows) {
        final messageId = row['message_id'] as String;
        final reaction = row['reaction'] as String;
        final group = counts.putIfAbsent(messageId, () => <String, int>{});
        group[reaction] = (group[reaction] ?? 0) + 1;
        if (row['user_id'] == GCBackend.currentUser?.id) mine[messageId] = reaction;
      }
      if (!mounted) return;
      setState(() {
        messageReactionCounts = counts;
        myMessageReactions = mine;
      });
    } catch (_) {
      // Message text remains usable if reaction data cannot refresh.
    }
  }

  void _replyToMessage(GCMessage message) {
    final body = message.isMedia
        ? switch (message.type) {
            GCMessageType.image => 'Photo',
            GCMessageType.video => 'Video',
            GCMessageType.gif => 'GIF',
            GCMessageType.text => message.body ?? 'Message',
          }
        : (message.body ?? 'Message');
    setState(() {
      replyingToId = message.id;
      replyingToPreview = body;
    });
  }

  Future<void> _showMessageActions(
    GCMessage message, {
    required bool mine,
    required bool isPinned,
  }) async {
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss message actions',
      barrierColor: Colors.black.withValues(alpha: .58),
      transitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        void closeThen(VoidCallback action) {
          Navigator.of(dialogContext).pop();
          action();
        }

        Widget menuAction({
          required IconData icon,
          required String label,
          required VoidCallback onTap,
          Color color = Colors.white,
        }) => InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            child: Row(children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(width: 14),
              Expanded(child: Text(label, style: TextStyle(color: color, fontSize: 16))),
            ]),
          ),
        );

        return SafeArea(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(dialogContext).pop(),
            child: Center(
              child: GestureDetector(
                onTap: () {},
                child: Material(
                  color: Colors.transparent,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 330),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: const Color(0xFF202127),
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(color: Colors.white.withValues(alpha: .08)),
                            boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 22)],
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              for (final emoji in const ['❤️', '😂', '😮', '😢', '💯', '✅', '＋'])
                                GestureDetector(
                                  onTap: emoji == '＋'
                                      ? () => closeThen(() => _showAllReactions(message))
                                      : () => closeThen(() => _toggleReaction(message, emoji)),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
                                    child: Text(emoji, style: const TextStyle(fontSize: 23)),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          decoration: BoxDecoration(
                            color: const Color(0xFF202127).withValues(alpha: .97),
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(color: Colors.white.withValues(alpha: .08)),
                            boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 22)],
                          ),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 7, 16, 8),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Text(_messageTime(message.createdAt),
                                  style: const TextStyle(color: Colors.white54, fontSize: 12)),
                              ),
                            ),
                            menuAction(
                              icon: Icons.reply_rounded,
                              label: 'Reply',
                              onTap: () => closeThen(() => _replyToMessage(message)),
                            ),
                            menuAction(
                              icon: Icons.push_pin_outlined,
                              label: isPinned ? 'Unpin' : 'Pin',
                              onTap: () => closeThen(() => _togglePin(message)),
                            ),
                            menuAction(
                              icon: Icons.copy_rounded,
                              label: 'Copy',
                              onTap: () => closeThen(() async {
                                if (message.body != null) {
                                  await Clipboard.setData(ClipboardData(text: message.body!));
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text('Message copied')),
                                    );
                                  }
                                }
                              }),
                            ),
                            if (mine)
                              menuAction(
                                icon: Icons.delete_outline_rounded,
                                label: 'Unsend',
                                color: const Color(0xFFFF9BAA),
                                onTap: () => closeThen(() async {
                                  try {
                                    await GCSocialBackend.unsendMessage(message.id);
                                  } catch (error) {
                                    if (mounted) setState(() => errorText = 'Could not unsend message: $error');
                                  }
                                }),
                              ),
                          ]),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(scale: Tween<double>(begin: .96, end: 1).animate(curved), child: child),
        );
      },
    );
  }

  Future<void> _showAllReactions(GCMessage message) async {
    const reactions = ['❤️', '😂', '😮', '😢', '👍', '🙏', '🔥', '💯', '✅', '🥳', '👏', '😍'];
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF202127),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 26),
          child: Wrap(
            alignment: WrapAlignment.spaceEvenly,
            spacing: 14,
            runSpacing: 18,
            children: [
              for (final emoji in reactions)
                InkWell(
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(_toggleReaction(message, emoji));
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(7),
                    child: Text(emoji, style: const TextStyle(fontSize: 31)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _toggleReaction(GCMessage message, String reaction) async {
    if (savingMessageAction) return;
    setState(() => savingMessageAction = true);
    try {
      await GCSocialBackend.toggleMessageReaction(
        conversationId: widget.conversation.id,
        messageId: message.id,
        reaction: reaction,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not add reaction: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => savingMessageAction = false);
    }
  }

  Future<void> _togglePin(GCMessage message) async {
    if (savingMessageAction) return;
    setState(() => savingMessageAction = true);
    try {
      if (pinnedMessageIds.contains(message.id)) {
        await GCSocialBackend.unpinMessage(
          conversationId: widget.conversation.id,
          messageId: message.id,
        );
      } else {
        await GCSocialBackend.pinMessage(
          conversationId: widget.conversation.id,
          messageId: message.id,
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update pinned messages: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => savingMessageAction = false);
    }
  }

  Future<void> _showPinnedMessages() async {
    try {
      final rows = await GCSocialBackend.fetchPinnedMessages(widget.conversation.id);
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: const Color(0xFF171625),
        isScrollControlled: true,
        builder: (sheetContext) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * .55,
            child: Column(children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(18, 18, 18, 12),
                child: Row(children: [
                  Icon(Icons.push_pin_rounded, color: Color(0xFFD8B4FE)),
                  SizedBox(width: 9),
                  Text('Pinned messages', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                ]),
              ),
              const Divider(height: 1, color: Colors.white12),
              Expanded(
                child: rows.isEmpty
                    ? const Center(child: Text('No pinned messages.', style: TextStyle(color: Colors.white54)))
                    : ListView.separated(
                        padding: const EdgeInsets.all(12),
                        itemCount: rows.length,
                        separatorBuilder: (_, _) => const Divider(height: 1, color: Colors.white10),
                        itemBuilder: (context, index) {
                          final row = rows[index];
                          final message = GCMessage.fromMap(Map<String, dynamic>.from(row['message'] as Map));
                          final preview = message.isMedia
                              ? switch (message.type) {
                                  GCMessageType.image => 'Photo',
                                  GCMessageType.video => 'Video',
                                  GCMessageType.gif => 'GIF',
                                  GCMessageType.text => message.body ?? 'Message',
                                }
                              : (message.body ?? 'Message');
                          return ListTile(
                            leading: const Icon(Icons.push_pin_outlined, color: Color(0xFFD8B4FE)),
                            title: Text(preview, maxLines: 2, overflow: TextOverflow.ellipsis),
                            subtitle: Text(_messageTime(message.createdAt), style: const TextStyle(color: Colors.white54, fontSize: 11)),
                            trailing: IconButton(
                              tooltip: 'Unpin message',
                              onPressed: savingMessageAction ? null : () async {
                                await _togglePin(message);
                                if (sheetContext.mounted) Navigator.of(sheetContext).pop();
                              },
                              icon: const Icon(Icons.push_pin, color: Colors.white54),
                            ),
                          );
                        },
                      ),
              ),
            ]),
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not load pinned messages: $error')),
        );
      }
    }
  }

  void _showConversationDetails() {
    setState(() => detailsExpanded = !detailsExpanded);
  }

  Widget _buildConversationDetails() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
      decoration: BoxDecoration(
        color: const Color(0xFF171525),
        border: Border(bottom: BorderSide(color: Colors.white.withValues(alpha: .08))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 25,
                backgroundColor: const Color(0xFF29223B),
                backgroundImage: widget.otherPerson.avatarUrl == null ? null : NetworkImage(widget.otherPerson.avatarUrl!),
                child: widget.otherPerson.avatarUrl == null
                    ? Text(widget.otherPerson.initials, style: const TextStyle(color: Color(0xFFD8B4FE)))
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(nickname?.isNotEmpty == true ? nickname! : widget.otherPerson.fullName,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  Text(widget.otherPerson.handle, style: const TextStyle(color: Color(0xFFD8B4FE), fontSize: 12)),
                ],
              )),
              TextButton(onPressed: () => widget.onOpenProfile(widget.otherPerson), child: const Text('Profile')),
            ],
          ),
          const SizedBox(height: 16),
          const Text('NICKNAME', style: TextStyle(color: Colors.white54, fontSize: 10, letterSpacing: 1.2)),
          const SizedBox(height: 7),
          Row(children: [
            Expanded(child: TextField(
              controller: nicknameController,
              maxLength: 40,
              decoration: InputDecoration(
                hintText: 'Name shown only in your chat',
                counterText: '',
                filled: true,
                fillColor: _incomingColor,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide.none),
              ),
            )),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: sending ? null : () async {
                setState(() { sending = true; errorText = null; });
                try { await _saveNickname(nicknameController.text); }
                catch (e) { if (mounted) setState(() => errorText = 'Could not save nickname: $e'); }
                finally { if (mounted) setState(() => sending = false); }
              },
              child: const Text('Save'),
            ),
          ]),
          const SizedBox(height: 16),
          const Text('SHARED CHAT THEME', style: TextStyle(color: Colors.white54, fontSize: 10, letterSpacing: 1.2)),
          const SizedBox(height: 9),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final option in const ['default','violet','midnight','rose','ocean','emerald','sunset','mono','cyber'])
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: sending ? null : () async {
                    try { await _saveTheme(option); }
                    catch (e) { if (mounted) setState(() => errorText = 'Could not save chat theme: $e'); }
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: _gcChatPalettes[option]!.incoming,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: chatTheme == option ? _gcChatPalettes[option]!.accent : Colors.white12,
                        width: chatTheme == option ? 1.6 : 1,
                      ),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Container(width: 10, height: 10, decoration: BoxDecoration(shape: BoxShape.circle, color: _gcChatPalettes[option]!.accent)),
                      const SizedBox(width: 7),
                      Text(_gcChatThemeLabel(option), style: const TextStyle(fontSize: 11)),
                      if (chatTheme == option) ...[
                        const SizedBox(width: 5),
                        Icon(Icons.check, size: 13, color: _gcChatPalettes[option]!.accent),
                      ],
                    ]),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: OutlinedButton.icon(
              onPressed: sending ? null : _pickSharedBackground,
              icon: const Icon(Icons.image_outlined),
              label: const Text('Shared background'),
            )),
            if (sharedBackgroundPath != null) ...[
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Remove background',
                onPressed: sending ? null : () async {
                  try {
                    await GCSocialBackend.saveSharedChatTheme(
                      conversationId: widget.conversation.id,
                      preset: chatTheme,
                      backgroundPath: null,
                    );
                    if (mounted) setState(() { sharedBackgroundPath = null; sharedBackgroundUrl = null; });
                  } catch (e) {
                    if (mounted) setState(() => errorText = 'Could not remove background: $e');
                  }
                },
                icon: const Icon(Icons.delete_outline, color: Colors.white70),
              ),
            ],
          ]),
        ],
      ),
    );
  }

  @override
  void dispose() {
    themeSubscription?.cancel();
    pinnedSubscription?.cancel();
    typingStopTimer?.cancel();
    otherTypingTimer?.cancel();
    final channel = typingChannel;
    final wasTyping = isTyping;
    if (channel != null) {
      unawaited(() async {
        if (wasTyping) {
          try {
            await GCSocialBackend.sendTyping(channel, false);
          } catch (_) {}
        }
        try {
          await GCSocialBackend.stopWatchingTyping(channel);
        } catch (_) {}
      }());
    }
    controller.dispose();
    nicknameController.dispose();
    super.dispose();
  }

  Future<void> pickMedia({required bool video}) async {
    if (sending) return;
    final selected = await Navigator.of(context).push<List<GCMediaSelection>>(
      MaterialPageRoute(builder: (_) => GCMediaPickerPage(
        kind: video ? GCMediaPickerKind.videos : GCMediaPickerKind.images,
        maxSelection: 1,
        title: video ? 'Choose a video' : 'Choose a photo',
      )),
    );
    if (selected == null || selected.isEmpty || !mounted) return;
    final file = selected.first.file;
    final extension = selected.first.extension;
    final mime = selected.first.mimeType;
    const supported = {
      'image/jpeg', 'image/png', 'image/webp', 'image/gif',
      'video/mp4', 'video/quicktime', 'video/webm',
    };
    if (!supported.contains(mime)) {
      setState(() => errorText = 'That media format is not supported in chats.');
      return;
    }
    final type = video
        ? GCMessageType.video
        : extension == 'gif'
            ? GCMessageType.gif
            : GCMessageType.image;
    setState(() {
      sending = true;
      errorText = null;
    });
    try {
      final navigator = Navigator.of(context);
      final sourceBytes = await file.readAsBytes();
      final bytes = !video && type != GCMessageType.gif
          ? await navigator.push<Uint8List>(
              MaterialPageRoute(builder: (_) => GCImageEditorPage(
                bytes: sourceBytes, aspectRatio: 4 / 5, title: 'Edit chat photo',
              )),
            )
          : sourceBytes;
      if (bytes == null || !mounted) return;
      final uploadExtension = !video && type != GCMessageType.gif ? 'jpg' : extension;
      final uploadMime = !video && type != GCMessageType.gif ? 'image/jpeg' : mime;
      await GCSocialBackend.uploadMediaMessage(
        conversationId: widget.conversation.id,
        bytes: bytes,
        extension: uploadExtension,
        mimeType: uploadMime,
        type: type,
        replyToId: replyingToId,
      );
      if (mounted) {
        setState(() {
          replyingToId = null;
          replyingToPreview = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => errorText = 'Media could not be sent. Check that it is a supported file under 25 MB.');
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> send() async {
    final text = controller.text.trim();
    if (text.isEmpty || sending) return;
    _stopTyping();
    setState(() {
      sending = true;
      errorText = null;
    });
    try {
      await GCSocialBackend.sendTextMessage(
        conversationId: widget.conversation.id,
        text: text,
        replyToId: replyingToId,
      );
      controller.clear();
      if (mounted) {
        setState(() {
          replyingToId = null;
          replyingToPreview = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => errorText = 'Message could not be sent: $e');
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentId = GCBackend.currentUser?.id;
    return Scaffold(
      backgroundColor: _backgroundColor,
      appBar: AppBar(
        backgroundColor: _backgroundColor,
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 4,
        actions: [
          IconButton(
            tooltip: 'Refresh messages',
            onPressed: _refreshMessages,
            icon: Icon(Icons.refresh_rounded, color: _accentColor),
          ),
          IconButton(
            tooltip: 'Chat appearance and details',
            onPressed: _showConversationDetails,
            icon: Icon(Icons.palette_outlined, color: _accentColor),
          ),
        ],
        title: InkWell(onTap: _showConversationDetails, borderRadius: BorderRadius.circular(14), child: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundImage: widget.otherPerson.avatarUrl == null ? null : NetworkImage(widget.otherPerson.avatarUrl!),
              child: widget.otherPerson.avatarUrl == null ? const Icon(Icons.person_outline, size: 18) : null,
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(nickname?.isNotEmpty == true ? nickname! : widget.otherPerson.fullName, style: const TextStyle(fontSize: 16)),
                Text(
                  otherTyping ? 'Typing…' : widget.otherPerson.handle,
                  style: TextStyle(
                    fontSize: 11,
                    color: otherTyping ? _accentColor : const Color(0xFFD8B4FE),
                    fontWeight: otherTyping ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      ),
      body: Column(
        children: [
          if (pinnedMessageIds.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Material(
                color: _incomingColor,
                borderRadius: BorderRadius.circular(12),
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.push_pin_rounded, color: _accentColor, size: 19),
                  title: Text('Pinned messages · ${pinnedMessageIds.length}',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  subtitle: const Text('Open this chat’s pinned messages', style: TextStyle(color: Colors.white54, fontSize: 10)),
                  trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
                  onTap: _showPinnedMessages,
                ),
              ),
            ),
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: messages,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Center(child: Text('Could not load messages.', style: TextStyle(color: Colors.white54)));
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator(color: Color(0xFFD8B4FE)));
                }
                final rows = snapshot.data!;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _syncMessageReactions(rows);
                });
                final rowsById = <String, Map<String, dynamic>>{
                  for (final row in rows) row['id'] as String: row,
                };
                if (rows.isEmpty) {
                  return Container(
                    decoration: BoxDecoration(
                      color: _backgroundColor,
                      image: sharedBackgroundUrl == null ? null : DecorationImage(
                        image: NetworkImage(sharedBackgroundUrl!),
                        fit: BoxFit.cover,
                        colorFilter: ColorFilter.mode(Colors.black.withValues(alpha: .48), BlendMode.darken),
                      ),
                    ),
                    child: const Center(
                      child: Text('You’re connected. Say hello.', style: TextStyle(color: Colors.white70)),
                    ),
                  );
                }
                // The stream is ordered newest-first; reverse:true anchors the
                // first item at the bottom beside the composer.
                final displayRows = rows;
                return Container(
                  decoration: BoxDecoration(
                    color: _backgroundColor,
                    image: sharedBackgroundUrl == null ? null : DecorationImage(
                      image: NetworkImage(sharedBackgroundUrl!),
                      fit: BoxFit.cover,
                      colorFilter: ColorFilter.mode(Colors.black.withValues(alpha: .48), BlendMode.darken),
                    ),
                  ),
                  child: RefreshIndicator(
                    onRefresh: _refreshMessages,
                    child: ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  reverse: true,
                  itemCount: displayRows.length,
                  itemBuilder: (context, index) {
                    final messageRow = displayRows[index];
                    final message = GCMessage.fromMap(messageRow);
                    final mine = message.senderId == currentId;
                    final replyRow = message.replyToId == null ? null : rowsById[message.replyToId];
                    final replyType = replyRow?['message_type'] as String? ?? 'text';
                    final replyPreview = switch (replyType) {
                      'image' => 'Photo',
                      'video' => 'Video',
                      'gif' => 'GIF',
                      _ => replyRow?['body'] as String? ?? 'Message',
                    };
                    final reactions = messageReactionCounts[message.id] ?? const <String, int>{};
                    final isPinned = pinnedMessageIds.contains(message.id);
                    return GestureDetector(
                      key: ValueKey(message.id),
                      // Match familiar chat behaviour: a normal tap leaves
                      // the message alone; holding any message opens its actions.
                      onLongPress: () => _showMessageActions(
                        message,
                        mine: mine,
                        isPinned: isPinned,
                      ),
                      child: Align(
                        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .78),
                          margin: const EdgeInsets.only(bottom: 9),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: mine ? _outgoingColor : _incomingColor,
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(18),
                              topRight: const Radius.circular(18),
                              bottomLeft: Radius.circular(mine ? 18 : 5),
                              bottomRight: Radius.circular(mine ? 5 : 18),
                            ),
                            border: Border.all(color: Colors.white.withValues(alpha: .055)),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                            children: [
                              if (replyRow != null)
                                Container(
                                  width: double.infinity,
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: .18),
                                    borderRadius: BorderRadius.circular(9),
                                    border: Border(left: BorderSide(color: _accentColor, width: 3)),
                                  ),
                                  child: Text(replyPreview,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Colors.white70, fontSize: 11)),
                                ),
                              if (message.isMedia)
                                _GCMediaMessage(message: message)
                              else
                                Text(
                                  message.body ?? '',
                                  style: const TextStyle(color: Colors.white, height: 1.4),
                                ),
                              if (reactions.isNotEmpty) ...[
                                const SizedBox(height: 7),
                                Wrap(
                                  spacing: 5,
                                  runSpacing: 4,
                                  children: [
                                    for (final entry in reactions.entries)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withValues(alpha: .2),
                                          borderRadius: BorderRadius.circular(14),
                                          border: Border.all(
                                            color: myMessageReactions[message.id] == entry.key
                                                ? _accentColor
                                                : Colors.white12,
                                          ),
                                        ),
                                        child: Text('${entry.key} ${entry.value}',
                                          style: const TextStyle(fontSize: 11, color: Colors.white)),
                                      ),
                                  ],
                                ),
                              ],
                              const SizedBox(height: 5),
                              Row(mainAxisSize: MainAxisSize.min, children: [
                                if (isPinned)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 4),
                                    child: Icon(Icons.push_pin_rounded, size: 11, color: _accentColor),
                                  ),
                                Text(
                                  _messageTime(message.createdAt),
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: .58),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ]),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                    ),
                  ),
                );
              },
            ),
          ),
          if (detailsExpanded)
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: (MediaQuery.sizeOf(context).height -
                        MediaQuery.viewInsetsOf(context).bottom -
                        180)
                    .clamp(96.0, 340.0)
                    .toDouble(),
              ),
              child: SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: _buildConversationDetails(),
              ),
            ),
          if (errorText != null)
            Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(errorText!, style: const TextStyle(color: Colors.redAccent, fontSize: 12))),
          SafeArea(
            top: false,
            child: Container(
              decoration: BoxDecoration(
                color: _backgroundColor,
                border: Border(
                  top: BorderSide(color: Colors.white.withValues(alpha: .07)),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (replyingToId != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.fromLTRB(12, 7, 4, 7),
                        decoration: BoxDecoration(
                          color: _incomingColor,
                          borderRadius: BorderRadius.circular(12),
                          border: Border(left: BorderSide(color: _accentColor, width: 3)),
                        ),
                        child: Row(children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Replying to message',
                                  style: TextStyle(color: _accentColor, fontSize: 10, fontWeight: FontWeight.w800)),
                                const SizedBox(height: 2),
                                Text(replyingToPreview ?? 'Message',
                                  maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white70, fontSize: 12)),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Cancel reply',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => setState(() {
                              replyingToId = null;
                              replyingToPreview = null;
                            }),
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                        ]),
                      ),
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Attach photo or GIF',
                          onPressed: sending ? null : () => pickMedia(video: false),
                          icon: Icon(Icons.image_outlined, color: _accentColor),
                        ),
                        IconButton(
                          tooltip: 'Attach video',
                          onPressed: sending ? null : () => pickMedia(video: true),
                          icon: Icon(Icons.videocam_outlined, color: _accentColor),
                        ),
                        Expanded(
                          child: TextField(
                            controller: controller,
                            minLines: 1,
                            maxLines: 5,
                            textCapitalization: TextCapitalization.sentences,
                            onChanged: _onComposerChanged,
                            onSubmitted: (_) => send(),
                            decoration: InputDecoration(
                              hintText: 'Message…',
                              filled: true,
                              fillColor: _incomingColor,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(22),
                                borderSide: BorderSide.none,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 12,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          style: IconButton.styleFrom(
                            backgroundColor: _accentColor,
                            foregroundColor: Colors.black,
                            fixedSize: const Size(46, 46),
                          ),
                          onPressed: sending ? null : send,
                          icon: sending
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.send_rounded),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}


class _GCMediaMessage extends StatefulWidget {
  final GCMessage message;
  const _GCMediaMessage({required this.message});

  @override
  State<_GCMediaMessage> createState() => _GCMediaMessageState();
}

class _GCMediaMessageState extends State<_GCMediaMessage> {
  String? mediaUrl;
  bool loading = true;
  int refreshCount = 0;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(covariant _GCMediaMessage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.message.mediaPath != widget.message.mediaPath) {
      refreshCount = 0;
      _refresh();
    }
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    setState(() { loading = true; mediaUrl = null; });
    try {
      final url = await GCSocialBackend.createMediaUrl(widget.message.mediaPath!);
      if (mounted) setState(() { mediaUrl = url; loading = false; });
    } catch (_) {
      if (mounted) setState(() => loading = false);
    }
  }

  void _retryExpiredUrl() {
    if (refreshCount >= 2 || loading) return;
    refreshCount++;
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const SizedBox(width: 180, height: 120, child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
    }
    final url = mediaUrl;
    if (url == null) {
      return SizedBox(width: 180, height: 90, child: Center(child: TextButton(onPressed: _retryExpiredUrl, child: const Text('Reload media'))));
    }
    if (widget.message.type == GCMessageType.video) {
      return _GCVideoPlayer(key: ValueKey(url), url: url, onExpired: _retryExpiredUrl);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.network(
        url,
        width: 220,
        fit: BoxFit.cover,
        loadingBuilder: (context, child, progress) => progress == null
            ? child
            : const SizedBox(width: 180, height: 120, child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
        errorBuilder: (_, _, _) {
          if (refreshCount == 0) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _retryExpiredUrl();
            });
          }
          return SizedBox(width: 180, height: 90, child: Center(child: TextButton(onPressed: _retryExpiredUrl, child: const Text('Reload media'))));
        },
      ),
    );
  }
}

class _GCVideoPlayer extends StatefulWidget {
  final String url;
  final VoidCallback onExpired;
  const _GCVideoPlayer({super.key, required this.url, required this.onExpired});

  @override
  State<_GCVideoPlayer> createState() => _GCVideoPlayerState();
}

class _GCVideoPlayerState extends State<_GCVideoPlayer> {
  late final VideoPlayerController controller;
  late final Future<void> initialized;

  @override
  void initState() {
    super.initState();
    controller = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    initialized = controller.initialize();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: initialized,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return SizedBox(
            width: 200,
            height: 110,
            child: Center(child: TextButton(onPressed: widget.onExpired, child: const Text('Reload video'))),
          );
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return const SizedBox(width: 200, height: 110, child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
        }
        return SizedBox(
          width: 230,
          child: Column(children: [
            AspectRatio(aspectRatio: controller.value.aspectRatio, child: VideoPlayer(controller)),
            IconButton(
              onPressed: () => setState(() {
                controller.value.isPlaying ? controller.pause() : controller.play();
              }),
              icon: Icon(controller.value.isPlaying ? Icons.pause_circle : Icons.play_circle, size: 34),
            ),
          ]),
        );
      },
    );
  }
}

/// A real, read-only list of the selected account's accepted GC friends.
class GCFriendsListPage extends StatefulWidget {
  final String userId;
  final String profileName;
  final ValueChanged<GCProfile> onOpenProfile;

  const GCFriendsListPage({
    super.key,
    required this.userId,
    required this.profileName,
    required this.onOpenProfile,
  });

  @override
  State<GCFriendsListPage> createState() => _GCFriendsListPageState();
}

class _GCFriendsListPageState extends State<GCFriendsListPage> {
  late Future<List<GCProfile>> friends;

  @override
  void initState() {
    super.initState();
    friends = GCSocialBackend.fetchProfileFriends(widget.userId);
  }

  Future<void> reload() async {
    final next = GCSocialBackend.fetchProfileFriends(widget.userId);
    setState(() => friends = next);
    await next;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090912),
      appBar: AppBar(
        backgroundColor: const Color(0xFF090912),
        title: Text("${widget.profileName}'s friends"),
      ),
      body: FutureBuilder<List<GCProfile>>(
        future: friends,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: 7,
              itemBuilder: (_, _) => Container(
                height: 62,
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(color: const Color(0xFF171625), borderRadius: BorderRadius.circular(13)),
              ),
            );
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('Could not load this friends list.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white60)),
                  const SizedBox(height: 8),
                  Text('${snapshot.error}', textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white38, fontSize: 11)),
                  const SizedBox(height: 12),
                  FilledButton.tonal(onPressed: reload, child: const Text('Try again')),
                ]),
              ),
            );
          }
          final people = snapshot.data ?? const <GCProfile>[];
          if (people.isEmpty) {
            return const Center(
              child: Text('No friends to show yet.',
                  style: TextStyle(color: Colors.white54)),
            );
          }
          return RefreshIndicator(
            onRefresh: reload,
            color: const Color(0xFFD8B4FE),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              itemCount: people.length,
              separatorBuilder: (_, _) => const Divider(color: Colors.white10, height: 1),
              itemBuilder: (context, index) {
                final person = people[index];
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
                  leading: CircleAvatar(
                    radius: 23,
                    backgroundColor: const Color(0xFF29223B),
                    backgroundImage: person.avatarUrl == null ? null : NetworkImage(person.avatarUrl!),
                    child: person.avatarUrl == null
                        ? Text(person.initials, style: const TextStyle(color: Color(0xFFD8B4FE)))
                        : null,
                  ),
                  title: Text(person.fullName, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(person.handle, style: const TextStyle(color: Color(0xFFD8B4FE))),
                  trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white38),
                  onTap: () => widget.onOpenProfile(person),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
