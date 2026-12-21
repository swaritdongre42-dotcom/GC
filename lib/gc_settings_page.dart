import 'package:flutter/material.dart';

import 'gc_backend.dart';
import 'gc_profile.dart';
import 'gc_social_backend.dart';

class GCSettingsPage extends StatefulWidget {
  final GCProfile profile;
  final ValueChanged<GCProfile> onProfileChanged;
  final Future<void> Function() onSignOut;

  const GCSettingsPage({
    super.key,
    required this.profile,
    required this.onProfileChanged,
    required this.onSignOut,
  });

  @override
  State<GCSettingsPage> createState() => _GCSettingsPageState();
}

class _GCSettingsPageState extends State<GCSettingsPage> {
  late bool isPrivate;
  bool savingVisibility = false;
  bool loadingBlocks = true;
  List<String> blockedIds = const [];
  String? errorText;
  bool signingOut = false;
  bool deletingAccount = false;

  @override
  void initState() {
    super.initState();
    isPrivate = widget.profile.isPrivate;
    _loadBlocked();
  }

  Future<void> _loadBlocked() async {
    try {
      final ids = await GCSocialBackend.fetchBlockedUserIds();
      if (!mounted) return;
      setState(() { blockedIds = ids; loadingBlocks = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { loadingBlocks = false; errorText = 'Could not load blocked accounts: $e'; });
    }
  }

  Future<void> _setVisibility(bool value) async {
    if (savingVisibility) return;
    setState(() { savingVisibility = true; errorText = null; });
    try {
      await GCBackend.setAccountVisibility(isPrivate: value);
      final updated = GCProfile(
        id: widget.profile.id,
        username: widget.profile.username,
        fullName: widget.profile.fullName,
        bio: widget.profile.bio,
        avatarUrl: widget.profile.avatarUrl,
        createdAt: widget.profile.createdAt,
        updatedAt: widget.profile.updatedAt,
        isPrivate: value,
      );
      if (!mounted) return;
      setState(() => isPrivate = value);
      widget.onProfileChanged(updated);
    } catch (e) {
      if (mounted) setState(() => errorText = 'Could not update account visibility: $e');
    } finally {
      if (mounted) setState(() => savingVisibility = false);
    }
  }

  Future<void> _unblock(String id) async {
    try {
      await GCSocialBackend.unblockUser(id);
      if (!mounted) return;
      setState(() => blockedIds = blockedIds.where((item) => item != id).toList());
    } catch (e) {
      if (mounted) setState(() => errorText = 'Could not unblock account: $e');
    }
  }

  Future<void> _confirmDeleteAccount() async {
    final controller = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF171625),
        title: const Text('Delete your GC account?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('This permanently removes your account and associated GC data. This action cannot be undone.'),
            const SizedBox(height: 16),
            const Text('Type DELETE to confirm.', style: TextStyle(color: Colors.white70)),
            const SizedBox(height: 8),
            TextField(
              controller: controller,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(hintText: 'DELETE'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB83B55)),
            onPressed: () => Navigator.pop(dialogContext, controller.text.trim() == 'DELETE'),
            child: const Text('Permanently delete'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (confirmed != true || !mounted) return;
    setState(() { deletingAccount = true; errorText = null; });
    try {
      await GCBackend.deleteAccount();
      // The Supabase auth event returns the app to the signed-out screen.
    } catch (e) {
      if (mounted) setState(() => errorText = 'Account deletion failed. Your account has not been confirmed as deleted. $e');
    } finally {
      if (mounted) setState(() => deletingAccount = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090912),
      appBar: AppBar(
        backgroundColor: const Color(0xFF090912),
        title: const Text('Settings'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
        children: [
          const Text('PRIVACY', style: TextStyle(color: Color(0xFFD8B4FE), fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(color: const Color(0xFF171625), borderRadius: BorderRadius.circular(16)),
            child: SwitchListTile(
              value: isPrivate,
              onChanged: savingVisibility ? null : _setVisibility,
              title: const Text('Private account', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(isPrivate
                  ? 'Your profile remains discoverable, but private content is reserved for accepted friends.'
                  : 'Your profile is public. Anyone signed in can view public content.'),
              activeThumbColor: const Color(0xFFD8B4FE),
              secondary: const Icon(Icons.lock_outline, color: Color(0xFFD8B4FE)),
            ),
          ),
          if (savingVisibility)
            const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator(minHeight: 2)),
          const SizedBox(height: 24),
          const Text('YOUR CONTENT', style: TextStyle(color: Color(0xFFD8B4FE), fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(color: const Color(0xFF171625), borderRadius: BorderRadius.circular(16)),
            child: ListTile(
              leading: const Icon(Icons.bookmark_outline_rounded, color: Color(0xFFD8B4FE)),
              title: const Text('Saved posts', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('Posts you save are private to your account.'),
              trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const GCSavedPostsPage()),
              ),
            ),
          ),
          const SizedBox(height: 28),
          const Text('BLOCKED ACCOUNTS', style: TextStyle(color: Color(0xFFD8B4FE), fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          if (loadingBlocks)
            const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(strokeWidth: 2)))
          else if (blockedIds.isEmpty)
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: const Color(0xFF171625), borderRadius: BorderRadius.circular(16)),
              child: const Text('You have not blocked anyone.', style: TextStyle(color: Colors.white60)),
            )
          else
            Container(
              decoration: BoxDecoration(color: const Color(0xFF171625), borderRadius: BorderRadius.circular(16)),
              child: Column(
                children: [
                  for (final id in blockedIds)
                    FutureBuilder<GCProfile?>(
                      future: GCBackend.fetchProfile(id),
                      builder: (context, snapshot) {
                        final person = snapshot.data;
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundImage: person?.avatarUrl == null ? null : NetworkImage(person!.avatarUrl!),
                            child: person?.avatarUrl == null ? const Icon(Icons.person_outline) : null,
                          ),
                          title: Text(person?.fullName ?? 'GC account'),
                          subtitle: Text(person?.handle ?? ''),
                          trailing: TextButton(onPressed: () => _unblock(id), child: const Text('Unblock')),
                        );
                      },
                    ),
                ],
              ),
            ),
          const SizedBox(height: 28),
          const Text('ACCOUNT', style: TextStyle(color: Color(0xFFD8B4FE), fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(color: const Color(0xFF171625), borderRadius: BorderRadius.circular(16)),
            child: Column(children: [
              ListTile(
                leading: const Icon(Icons.logout_rounded, color: Color(0xFFD8B4FE)),
                title: const Text('Log out', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Sign out of GC on this device.'),
                trailing: signingOut ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.chevron_right_rounded, color: Colors.white54),
                onTap: signingOut || deletingAccount ? null : () async {
                  setState(() { signingOut = true; errorText = null; });
                  try { await widget.onSignOut(); }
                  catch (e) { if (mounted) setState(() => errorText = 'Could not log out: $e'); }
                  finally { if (mounted) setState(() => signingOut = false); }
                },
              ),
              const Divider(height: 1, color: Colors.white10),
              ListTile(
                leading: const Icon(Icons.delete_forever_outlined, color: Color(0xFFFF8A9A)),
                title: const Text('Delete account', style: TextStyle(color: Color(0xFFFF8A9A), fontWeight: FontWeight.w700)),
                subtitle: const Text('Permanently delete your GC account and data.'),
                trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
                onTap: deletingAccount || signingOut ? null : _confirmDeleteAccount,
              ),
            ]),
          ),
          if (errorText != null) ...[
            const SizedBox(height: 16),
            Text(errorText!, style: const TextStyle(color: Colors.redAccent)),
          ],
        ],
      ),
    );
  }
}


class GCSavedPostsPage extends StatelessWidget {
  const GCSavedPostsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090912),
      appBar: AppBar(
        backgroundColor: const Color(0xFF090912),
        title: const Text('Saved posts'),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              Icon(Icons.bookmark_border_rounded, size: 48, color: Color(0xFFD8B4FE)),
              SizedBox(height: 16),
              Text('Your saved posts', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
              SizedBox(height: 8),
              Text(
                'Saved posts will appear here and remain visible only to you.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white54, height: 1.5),
              ),
              SizedBox(height: 12),
              Text(
                'Saving will become active when GC posts are connected to the post service.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white38, fontSize: 11, height: 1.45),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
