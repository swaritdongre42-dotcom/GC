import 'package:flutter/material.dart';

import 'gc_backend.dart';
import 'gc_profile.dart';
import 'gc_social_backend.dart';
import 'gc_social_models.dart';

class GCFriendActions extends StatefulWidget {
  final GCProfile profile;
  const GCFriendActions({super.key, required this.profile});

  @override
  State<GCFriendActions> createState() => _GCFriendActionsState();
}

class _GCFriendActionsState extends State<GCFriendActions> {
  Map<String, dynamic>? relationship;
  bool loading = true;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    try {
      final result = await GCSocialBackend.fetchRelationship(widget.profile.id);
      if (!mounted) return;
      setState(() {
        relationship = result;
        loading = false;
        error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        loading = false;
        error = 'Could not load friendship status. Please try again.';
      });
    }
  }

  Future<void> act(Future<void> Function() action) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
      await refresh();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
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

    Widget button(String label, VoidCallback callback, {bool outlined = false}) {
      return outlined
          ? OutlinedButton(onPressed: busy ? null : callback, child: Text(label))
          : FilledButton(onPressed: busy ? null : callback, child: Text(label));
    }

    return Column(
      children: [
        if (status == 'accepted')
          const Chip(avatar: Icon(Icons.check_circle, size: 18), label: Text('Friends'))
        else if (isIncoming)
          Wrap(
            spacing: 10,
            children: [
              button('Accept request', () => act(() => GCSocialBackend.respondToFriendRequest(
                    requestId: row!['id'] as String, accept: true))),
              button('Decline', () => act(() => GCSocialBackend.respondToFriendRequest(
                    requestId: row!['id'] as String, accept: false)), outlined: true),
            ],
          )
        else if (isOutgoing)
          button('Cancel request', () => act(() => GCSocialBackend.cancelFriendRequest(
                row!['id'] as String)), outlined: true)
        else
          button('Add friend', () => act(() => GCSocialBackend.sendFriendRequest(widget.profile.id))),
        if (busy) const Padding(
          padding: EdgeInsets.only(top: 8),
          child: LinearProgressIndicator(minHeight: 2),
        ),
        if (error != null)
          Padding(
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
    await GCSocialBackend.respondToFriendRequest(requestId: request.id, accept: accept);
    await refresh();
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
              title: Text(person?.fullName ?? (snapshot.hasError ? 'Profile unavailable' : 'Loading profile…')),
              subtitle: Text(person?.handle ?? ''),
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
                        await GCSocialBackend.cancelFriendRequest(request.id);
                        await refresh();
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
                  ? const Text('Could not load incoming requests.', style: TextStyle(color: Colors.white54))
                  : requestList(snapshot.data ?? const [], received: true),
            ),
            const SizedBox(height: 28),
            const Text('Sent', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
            FutureBuilder<List<GCFriendRequest>>(
              future: outgoing,
              builder: (context, snapshot) => snapshot.hasError
                  ? const Text('Could not load outgoing requests.', style: TextStyle(color: Colors.white54))
                  : requestList(snapshot.data ?? const [], received: false),
            ),
          ],
        ),
      ),
    );
  }
}
