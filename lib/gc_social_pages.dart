import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

import 'gc_backend.dart';
import 'gc_profile.dart';
import 'gc_social_backend.dart';
import 'gc_social_models.dart';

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
  const GCFriendsCount({super.key, required this.userId, this.expanded = false});

  @override
  Widget build(BuildContext context) {
    final content = FutureBuilder<int>(
      future: GCSocialBackend.fetchFriendCount(userId),
      builder: (context, snapshot) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(snapshot.hasData ? snapshot.data.toString() : '—',
              style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
          const SizedBox(height: 3),
          const Text('Friends', style: TextStyle(color: Colors.white54, fontSize: 11)),
        ],
      ),
    );
    return expanded ? Expanded(child: content) : content;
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
        loading = false; error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { loading = false; error = 'Could not load relationship: $e'; });
    }
  }

  Future<void> act(Future<void> Function() action) async {
    setState(() { busy = true; error = null; });
    try { await action(); await refresh(); }
    catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => busy = false); }
  }

  Future<bool> confirm(String title, String message, String action) async {
    return await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF201E30),
        title: Text(title), content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF9C435A)),
            onPressed: () => Navigator.pop(dialogContext, true), child: Text(action)),
        ],
      ),
    ) ?? false;
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: Color(0xFFD8B4FE),
        ),
      );
    }
    final row = relationship;
    final status = row?['status'] as String?;
    final currentId = GCBackend.currentUser?.id;
    final isIncoming = status == 'pending' && row?['receiver_id'] == currentId;
    final isOutgoing = status == 'pending' && row?['sender_id'] == currentId;
    Widget button(String label, VoidCallback callback, {bool outlined = false}) =>
      outlined ? OutlinedButton(onPressed: busy ? null : callback, child: Text(label))
        : FilledButton(onPressed: busy ? null : callback, child: Text(label));

    return Column(children: [
      if (blockedEitherWay) ...[
        Text(blockedByMe ? 'You blocked this account.' : 'This account is unavailable.',
          style: const TextStyle(color: Colors.white70)),
        if (blockedByMe) button('Unblock',
          () => act(() => GCSocialBackend.unblockUser(widget.profile.id)), outlined: true),
      ] else if (status == 'accepted') ...[
        const Chip(avatar: Icon(Icons.check_circle, size: 18), label: Text('Friends')),
        const SizedBox(height: 8),
        Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 6, children: [
          FilledButton.icon(
            onPressed: busy
                ? null
                : () {
                    final navigator = Navigator.of(context);
                    act(() async {
                      final conversation =
                          await GCSocialBackend.getOrCreateDirectConversation(
                        widget.profile.id,
                      );
                      if (!mounted) return;
                      navigator.push(
                        MaterialPageRoute(
                          builder: (_) => GCConversationPage(
                            conversation: conversation,
                            otherPerson: widget.profile,
                            onOpenProfile: widget.onOpenProfile ?? (_) {},
                          ),
                        ),
                      );
                    });
                  },
            icon: const Icon(Icons.chat_bubble_outline), label: const Text('Message')),
          button('Unfriend', () async {
            if (await confirm('Unfriend ${widget.profile.fullName}?',
              'This removes the friendship and messaging access. You can send a new request later.', 'Unfriend')) {
              act(() => GCSocialBackend.unfriend(widget.profile.id));
            }
          }, outlined: true),
        ]),
      ] else if (isIncoming)
        Wrap(spacing: 10, children: [
          button('Accept request', () => act(() => GCSocialBackend.respondToFriendRequest(
            requestId: row!['id'] as String, accept: true))),
          button('Decline', () => act(() => GCSocialBackend.respondToFriendRequest(
            requestId: row!['id'] as String, accept: false)), outlined: true),
        ])
      else if (isOutgoing)
        button('Cancel request', () => act(() => GCSocialBackend.cancelFriendRequest(
          row!['id'] as String)), outlined: true)
      else
        button(widget.profile.isPrivate ? 'Request to follow' : 'Add friend',
          () => act(() => GCSocialBackend.sendFriendRequest(widget.profile.id))),
      if (!blockedEitherWay)
        TextButton(
          onPressed: busy ? null : () async {
            if (await confirm('Block ${widget.profile.fullName}?',
              'They will not be able to send you friend requests or message you. Your friendship, if any, will be removed.', 'Block')) {
              act(() => GCSocialBackend.blockUser(widget.profile.id));
            }
          },
          child: const Text('Block account', style: TextStyle(color: Color(0xFFFF8A9A)))),
      if (busy) const Padding(padding: EdgeInsets.only(top: 8),
        child: LinearProgressIndicator(minHeight: 2)),
      if (error != null) Padding(padding: const EdgeInsets.only(top: 8),
        child: Text(error!, textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.redAccent, fontSize: 12))),
    ]);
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

  @override
  void initState() {
    super.initState();
    conversations = GCBackend.isReady
        ? GCSocialBackend.fetchConversations()
        : Future.value(<GCConversation>[]);
  }

  Future<void> reload() async {
    setState(() => conversations = GCBackend.isReady
        ? GCSocialBackend.fetchConversations()
        : Future.value(<GCConversation>[]));
    await conversations;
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
                            decoration: BoxDecoration(
                              color: const Color(0xFF171625),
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
                              onTap: person == null ? null : () {
                                Navigator.of(context).push(MaterialPageRoute(
                                  builder: (_) => GCConversationPage(
                                    conversation: conversation,
                                    otherPerson: person,
                                    onOpenProfile: widget.onOpenProfile,
                                  ),
                                ));
                              },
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
  late final Stream<List<Map<String, dynamic>>> messages;
  StreamSubscription<List<Map<String, dynamic>>>? themeSubscription;

  @override
  void initState() {
    super.initState();
    messages = GCSocialBackend.watchMessages(widget.conversation.id);
    _loadPreferences();
    _watchSharedTheme();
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
      setState(() {
        nickname = values['nickname'] as String?;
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
    if (mounted) setState(() => nickname = value.trim().isEmpty ? null : value.trim());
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
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 82);
    if (picked == null || !mounted) return;
    setState(() { sending = true; errorText = null; });
    try {
      final extension = picked.name.contains('.') ? picked.name.split('.').last.toLowerCase() : 'jpg';
      final path = await GCSocialBackend.uploadSharedChatBackground(
        conversationId: widget.conversation.id,
        bytes: await picked.readAsBytes(),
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

  Future<void> _editNickname() async {
    final field = TextEditingController(text: nickname ?? '');
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF201E30),
        title: const Text('Set nickname'),
        content: TextField(controller: field, maxLength: 40, autofocus: true,
          decoration: const InputDecoration(hintText: 'Nickname for this chat')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialogContext, field.text), child: const Text('Save')),
        ],
      ),
    );
    field.dispose();
    if (value == null) return;
    try {
      await _saveNickname(value);
    } catch (e) {
      if (mounted) setState(() => errorText = 'Could not save nickname: $e');
    }
  }

  Future<void> _showConversationDetails() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF171525),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 38, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(4))),
            const SizedBox(height: 20),
            CircleAvatar(radius: 34,
              backgroundImage: widget.otherPerson.avatarUrl == null ? null : NetworkImage(widget.otherPerson.avatarUrl!),
              child: widget.otherPerson.avatarUrl == null ? const Icon(Icons.person_outline, size: 30) : null),
            const SizedBox(height: 10),
            Text(nickname?.isNotEmpty == true ? nickname! : widget.otherPerson.fullName,
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
            Text(widget.otherPerson.handle, style: const TextStyle(color: Color(0xFFD8B4FE))),
            const SizedBox(height: 18),
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('View profile'),
              onTap: () {
                Navigator.pop(sheetContext);
                widget.onOpenProfile(widget.otherPerson);
              },
            ),
            ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Change nickname'),
              subtitle: Text(nickname ?? 'Set a name visible only to you'),
              onTap: () { Navigator.pop(sheetContext); _editNickname(); }),
            ListTile(leading: const Icon(Icons.palette_outlined), title: const Text('Chat theme'),
              subtitle: Text(chatTheme[0].toUpperCase() + chatTheme.substring(1)),
              onTap: () async {
                Navigator.pop(sheetContext);
                final selected = await showModalBottomSheet<String>(
                  context: context, backgroundColor: const Color(0xFF171525),
                  builder: (themeContext) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Padding(padding: EdgeInsets.all(18), child: Text('Choose chat theme', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(18, 0, 18, 8),
                      child: Text(
                        'Shared appearance · both people see the same theme',
                        style: TextStyle(color: Colors.white60, fontSize: 12),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final option in const [
                            'default', 'violet', 'midnight', 'rose',
                            'ocean', 'emerald', 'sunset', 'mono', 'cyber',
                          ])
                            ActionChip(
                              avatar: CircleAvatar(
                                radius: 9,
                                backgroundColor: _gcChatPalettes[option]!.accent,
                                child: chatTheme == option
                                    ? const Icon(Icons.check, size: 12, color: Colors.black)
                                    : null,
                              ),
                              label: Text(_gcChatThemeLabel(option)),
                              backgroundColor: chatTheme == option
                                  ? _gcChatPalettes[option]!.incoming
                                  : const Color(0xFF242235),
                              onPressed: () => Navigator.pop(themeContext, option),
                            ),
                        ],
                      ),
                    ),
                    ListTile(
                      leading: const Icon(Icons.image_outlined),
                      title: const Text('Use a shared background image'),
                      subtitle: const Text('Both people in this chat will see it'),
                      onTap: () { Navigator.pop(themeContext); _pickSharedBackground(); },
                    ),
                    if (sharedBackgroundPath != null)
                      ListTile(
                        leading: const Icon(Icons.image_not_supported_outlined),
                        title: const Text('Remove shared background'),
                        onTap: () async {
                          Navigator.pop(themeContext);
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
                      ),
                  ])),
                );
                if (selected != null) {
                  try { await _saveTheme(selected); }
                  catch (e) { if (mounted) setState(() => errorText = 'Could not save chat theme: $e'); }
                }
              }),
          ]),
        ),
      ),
    );
  }

  @override
  void dispose() {
    themeSubscription?.cancel();
    controller.dispose();
    super.dispose();
  }

  Future<void> pickMedia({required bool video}) async {
    if (sending) return;
    final picker = ImagePicker();
    final file = video
        ? await picker.pickVideo(source: ImageSource.gallery)
        : await picker.pickImage(source: ImageSource.gallery);
    if (file == null || !mounted) return;
    final extension = file.name.contains('.')
        ? file.name.split('.').last.toLowerCase()
        : (video ? 'mp4' : 'jpg');
    final mime = switch (extension) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      'mp4' => 'video/mp4',
      'mov' => 'video/quicktime',
      'webm' => 'video/webm',
      _ => '',
    };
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
      final bytes = await file.readAsBytes();
      await GCSocialBackend.uploadMediaMessage(
        conversationId: widget.conversation.id,
        bytes: bytes,
        extension: extension,
        mimeType: mime,
        type: type,
      );
    } catch (e) {
      if (mounted) setState(() => errorText = 'Media could not be sent. Check that it is a supported file under 25 MB.');
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> send() async {
    final text = controller.text.trim();
    if (text.isEmpty || sending) return;
    setState(() {
      sending = true;
      errorText = null;
    });
    try {
      await GCSocialBackend.sendTextMessage(
        conversationId: widget.conversation.id,
        text: text,
      );
      controller.clear();
    } catch (e) {
      if (mounted) setState(() => errorText = 'Message could not be sent. Check your connection and try again.');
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
                Text(widget.otherPerson.handle, style: const TextStyle(fontSize: 11, color: Color(0xFFD8B4FE))),
              ],
            ),
          ],
        ),
      ),
      ),
      body: Column(
        children: [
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
                  child: ListView.builder(
                  padding: const EdgeInsets.all(16),
                  reverse: true,
                  itemCount: displayRows.length,
                  itemBuilder: (context, index) {
                    final message = GCMessage.fromMap(displayRows[index]);
                    final mine = message.senderId == currentId;
                    return GestureDetector(
                      onLongPress: message.isMedia
                          ? null
                          : () async {
                              await Clipboard.setData(
                                ClipboardData(text: message.body ?? ''),
                              );
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Message copied'),
                                  duration: Duration(seconds: 1),
                                ),
                              );
                            },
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
                              if (message.isMedia)
                                _GCMediaMessage(message: message)
                              else
                                Text(
                                  message.body ?? '',
                                  style: const TextStyle(color: Colors.white, height: 1.4),
                                ),
                              const SizedBox(height: 5),
                              Text(
                                _messageTime(message.createdAt),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: .58),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
                );
              },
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
                child: Row(
                  children: [
                    PopupMenuButton<String>(
                      tooltip: 'Attach media',
                      enabled: !sending,
                      icon: Icon(Icons.add_circle_outline, color: _accentColor),
                      onSelected: (kind) {
                        if (kind == 'gif') {
                          pickMedia(video: false);
                        } else {
                          pickMedia(video: kind == 'video');
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'photo',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.image_outlined),
                            title: Text('Photo'),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'gif',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.gif),
                            title: Text('GIF from device'),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'video',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.videocam_outlined),
                            title: Text('Video'),
                          ),
                        ),
                      ],
                    ),
                    Expanded(
                      child: TextField(
                        controller: controller,
                        minLines: 1,
                        maxLines: 5,
                        textCapitalization: TextCapitalization.sentences,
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
              ),
            ),
          ),
          ),
        ],
      ),
    );
  }
}


class _GCMediaMessage extends StatelessWidget {
  final GCMessage message;
  const _GCMediaMessage({required this.message});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String>(
      future: GCSocialBackend.createMediaUrl(message.mediaPath!),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const SizedBox(
            width: 180,
            height: 120,
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        if (message.type == GCMessageType.video) {
          return _GCVideoPlayer(url: snapshot.data!);
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.network(
            snapshot.data!,
            width: 220,
            fit: BoxFit.cover,
            loadingBuilder: (context, child, progress) => progress == null
                ? child
                : const SizedBox(width: 180, height: 120, child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
            errorBuilder: (_, _, _) => const SizedBox(width: 180, height: 90, child: Center(child: Text('Media unavailable'))),
          ),
        );
      },
    );
  }
}

class _GCVideoPlayer extends StatefulWidget {
  final String url;
  const _GCVideoPlayer({required this.url});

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
        if (snapshot.hasError) return const SizedBox(width: 200, height: 110, child: Center(child: Text('Video unavailable')));
        if (snapshot.connectionState != ConnectionState.done) return const SizedBox(width: 200, height: 110, child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
        return SizedBox(
          width: 230,
          child: Column(
            children: [
              AspectRatio(aspectRatio: controller.value.aspectRatio, child: VideoPlayer(controller)),
              IconButton(
                onPressed: () => setState(() {
                  controller.value.isPlaying ? controller.pause() : controller.play();
                }),
                icon: Icon(controller.value.isPlaying ? Icons.pause_circle : Icons.play_circle, size: 34),
              ),
            ],
          ),
        );
      },
    );
  }
}
