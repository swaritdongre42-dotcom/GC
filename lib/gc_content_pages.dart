import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';

import 'gc_content_backend.dart';
import 'gc_content_drafts.dart';
import 'gc_profile.dart';
import 'gc_settings_page.dart';
import 'gc_media_picker.dart';
import 'gc_social_backend.dart';
import 'gc_safety_pages.dart';

const _contentBg = Color(0xFF090912);
const _contentSurface = Color(0xFF171625);
const _contentAccent = Color(0xFFD8B4FE);
const _contentPurple = Color(0xFF8B5CF6);

class GCContentPage extends StatefulWidget {
  final String currentUserId;
  final GCProfile profile;
  final ValueChanged<GCProfile> onProfileChanged;
  final Future<void> Function() onSignOut;
  final bool isActive;
  const GCContentPage({
    super.key,
    required this.currentUserId,
    required this.profile,
    required this.onProfileChanged,
    required this.onSignOut,
    this.isActive = true,
  });

  @override
  State<GCContentPage> createState() => _GCContentPageState();
}

class _GCContentPageState extends State<GCContentPage> {
  int _refreshKey = 0;
  String _feedMode = 'for_you';

  Widget _feedModeChoice(String value, String label) {
    final selected = _feedMode == value;
    return Expanded(
      child: GestureDetector(
        onTap: selected ? null : () => setState(() => _feedMode = value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? _contentPurple : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: selected ? Colors.white : Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            )),
        ),
      ),
    );
  }

  Future<void> _create() async {
    final type = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const GCContentTypePage()),
    );
    if (type == null || !mounted) return;
    if (type == 'drafts') {
      final published = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => const GCDraftsPage()),
      );
      if (published == true && mounted) setState(() => _refreshKey++);
      return;
    }
    final published = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => GCComposeContentPage(contentType: type)),
    );
    if (published == true && mounted) setState(() => _refreshKey++);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Stack(fit: StackFit.expand, children: [
      GCReelsFeed(
        key: ValueKey('reels-$_refreshKey-$_feedMode'),
        currentUserId: widget.currentUserId,
        isActive: widget.isActive,
        followingOnly: _feedMode == 'following',
      ),
      Positioned(
        top: 6,
        left: 14,
        right: 204,
        child: Container(
          height: 42,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: .48),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withValues(alpha: .12)),
          ),
          child: Row(children: [
            _feedModeChoice('for_you', 'For you'),
            _feedModeChoice('following', 'Following'),
          ]),
        ),
      ),
      Positioned(
        top: 0,
        right: 8,
        child: Row(children: [
          IconButton(
            tooltip: 'Refresh reels',
            onPressed: () => setState(() => _refreshKey++),
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
          ),
          IconButton(tooltip: 'Search content', onPressed: () {
            Navigator.of(context).push(MaterialPageRoute(builder: (_) =>
              GCContentSearchPage(currentUserId: widget.currentUserId)));
          }, icon: const Icon(Icons.search_rounded, color: Colors.white)),
          IconButton(tooltip: 'Settings', onPressed: () {
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => GCSettingsPage(
              profile: widget.profile,
              onProfileChanged: widget.onProfileChanged,
              onSignOut: widget.onSignOut,
            )));
          }, icon: const Icon(Icons.settings_outlined, color: Colors.white)),
          IconButton(tooltip: 'Create post or reel', onPressed: _create,
            icon: const Icon(Icons.add_circle_outline_rounded, color: Colors.white, size: 29)),
        ]),
      ),
    ]),
  );
}

class GCContentTypePage extends StatelessWidget {
  const GCContentTypePage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _contentBg,
    appBar: AppBar(backgroundColor: _contentBg, title: const Text('Create on GC')),
    body: ListView(padding: const EdgeInsets.all(18), children: [
      ListTile(
        leading: const Icon(Icons.photo_outlined, color: _contentAccent),
        title: const Text('New post'),
        subtitle: const Text('Share a photo or text update'),
        onTap: () => Navigator.pop(context, 'post'),
      ),
      ListTile(
        leading: const Icon(Icons.video_collection_outlined, color: _contentAccent),
        title: const Text('New reel'),
        subtitle: const Text('Share a short video'),
        onTap: () => Navigator.pop(context, 'reel'),
      ),
      const Divider(height: 24, color: Colors.white12),
      ListTile(
        leading: const Icon(Icons.drafts_outlined, color: _contentAccent),
        title: const Text('Drafts'),
        subtitle: const Text('Continue a post or reel saved on this device'),
        onTap: () => Navigator.pop(context, 'drafts'),
      ),
    ]),
  );
}

class GCDraftsPage extends StatefulWidget {
  const GCDraftsPage({super.key});

  @override
  State<GCDraftsPage> createState() => _GCDraftsPageState();
}

class _GCDraftsPageState extends State<GCDraftsPage> {
  List<GCContentDraft> _drafts = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final drafts = await GCContentDraftStore.loadAll();
      if (mounted) setState(() { _drafts = drafts; _loading = false; });
    } catch (error) {
      if (mounted) setState(() { _error = 'Could not load drafts: $error'; _loading = false; });
    }
  }

  Future<void> _openDraft(GCContentDraft draft) async {
    final published = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => GCComposeContentPage(
        contentType: draft.contentType,
        draft: draft,
      )),
    );
    if (!mounted) return;
    if (published == true) {
      Navigator.of(context).pop(true);
    } else {
      await _load();
    }
  }

  Future<void> _deleteDraft(GCContentDraft draft) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _contentSurface,
        title: const Text('Delete this draft?'),
        content: const Text('The saved text and local media copy will be removed from this device.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete', style: TextStyle(color: Color(0xFFFF8A9A))),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      await GCContentDraftStore.delete(draft.id);
      if (mounted) {
        setState(() => _drafts = _drafts.where((item) => item.id != draft.id).toList());
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not delete draft: $error')),
        );
      }
    }
  }

  String _dateLabel(DateTime value) {
    final local = value.toLocal();
    return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year} · ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _contentBg,
    appBar: AppBar(
      backgroundColor: _contentBg,
      title: const Text('Drafts'),
      actions: [
        IconButton(tooltip: 'Refresh drafts', onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh_rounded)),
      ],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator(color: _contentAccent))
        : _error != null
            ? Center(child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
                  const SizedBox(height: 12),
                  TextButton(onPressed: _load, child: const Text('Try again')),
                ]),
              ))
            : _drafts.isEmpty
                ? const Center(child: Padding(
                    padding: EdgeInsets.all(28),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.drafts_outlined, size: 54, color: _contentAccent),
                      SizedBox(height: 14),
                      Text('No drafts yet', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                      SizedBox(height: 7),
                      Text('Save a post or reel while creating it, then come back here to continue.',
                        textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, height: 1.45)),
                    ]),
                  ))
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
                      itemCount: _drafts.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final draft = _drafts[index];
                        final hasMedia = draft.mediaFilePath != null;
                        return Material(
                          color: _contentSurface,
                          borderRadius: BorderRadius.circular(16),
                          child: ListTile(
                            onTap: () => _openDraft(draft),
                            leading: Container(
                              width: 46,
                              height: 46,
                              decoration: BoxDecoration(
                                color: const Color(0xFF29223B),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                draft.isReel
                                    ? Icons.video_library_outlined
                                    : hasMedia ? Icons.image_outlined : Icons.notes_rounded,
                                color: _contentAccent,
                              ),
                            ),
                            title: Text(
                              draft.caption.isEmpty
                                  ? (draft.fileName ?? (draft.isReel ? 'Untitled reel' : 'Untitled post'))
                                  : draft.caption,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text(
                              '${draft.isReel ? 'Reel' : 'Post'} · ${_dateLabel(draft.updatedAt)}',
                              style: const TextStyle(color: Colors.white54, fontSize: 11),
                            ),
                            trailing: PopupMenuButton<String>(
                              tooltip: 'Draft options',
                              onSelected: (value) {
                                if (value == 'delete') _deleteDraft(draft);
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem<String>(
                                  value: 'delete',
                                  child: Row(children: [
                                    Icon(Icons.delete_outline_rounded, color: Color(0xFFFF8A9A)),
                                    SizedBox(width: 8),
                                    Text('Delete draft'),
                                  ]),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
  );
}

class GCComposeContentPage extends StatefulWidget {
  final String contentType;
  final GCContentDraft? draft;
  const GCComposeContentPage({super.key, required this.contentType, this.draft});
  @override
  State<GCComposeContentPage> createState() => _GCComposeContentPageState();
}

class _GCComposeContentPageState extends State<GCComposeContentPage> {
  final _caption = TextEditingController();
  Uint8List? _bytes;
  File? _sourceFile;
  String? _extension;
  String? _mimeType;
  String? _fileName;
  String? _error;
  String? _draftId;
  bool _busy = false;

  bool get _isReel => widget.contentType == 'reel';

  @override
  void initState() {
    super.initState();
    final draft = widget.draft;
    if (draft != null) {
      _draftId = draft.id;
      _caption.text = draft.caption;
      _extension = draft.extension;
      _mimeType = draft.mimeType;
      _fileName = draft.fileName;
      unawaited(_restoreDraft(draft));
    }
  }

  Future<void> _restoreDraft(GCContentDraft draft) async {
    final path = draft.mediaFilePath;
    if (path == null) return;
    try {
      final file = File(path);
      if (!await file.exists()) {
        if (mounted) setState(() => _error = 'The media file for this draft is no longer available. Choose it again before publishing.');
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _sourceFile = file;
        _bytes = bytes;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'GC could not restore this draft’s media. Choose the file again.');
    }
  }

  Future<void> _pick() async {
    try {
      final selected = await Navigator.of(context).push<List<GCMediaSelection>>(
        MaterialPageRoute(
          builder: (_) => GCMediaPickerPage(
            kind: _isReel ? GCMediaPickerKind.videos : GCMediaPickerKind.images,
            maxSelection: 1,
            title: _isReel ? 'Choose a video' : 'Choose a photo',
          ),
        ),
      );
      if (selected == null || selected.isEmpty || !mounted) return;
      final media = selected.first;
      const images = {'image/jpeg', 'image/png', 'image/webp', 'image/gif'};
      const videos = {'video/mp4', 'video/webm', 'video/quicktime'};
      if (!(_isReel ? videos : images).contains(media.mimeType)) {
        setState(() => _error = 'That media format is not supported by GC yet.');
        return;
      }
      final sourceData = await media.file.readAsBytes();
      if (!mounted) return;
      if (sourceData.isEmpty) {
        setState(() => _error = 'That file is empty or unavailable.');
        return;
      }
      // Keep the original media unchanged. The feed renderer handles the
      // source aspect ratio instead of stretching the upload.
      setState(() {
        _sourceFile = media.file;
        _bytes = sourceData;
        _extension = media.extension;
        _mimeType = media.mimeType;
        _fileName = media.file.uri.pathSegments.last;
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not open media: $error');
    }
  }

  Future<void> _saveDraft() async {
    if (_busy) return;
    if (_caption.text.trim().isEmpty && _bytes == null) {
      setState(() => _error = 'Add a caption or choose media before saving a draft.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final draft = await GCContentDraftStore.save(
        id: _draftId,
        contentType: widget.contentType,
        caption: _caption.text,
        sourceFile: _sourceFile,
        mediaBytes: _sourceFile == null ? _bytes : null,
        extension: _extension,
        mimeType: _mimeType,
        fileName: _fileName,
      );
      if (!mounted) return;
      setState(() => _draftId = draft.id);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Draft saved on this device.')),
      );
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not save this draft: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _publish() async {
    if (_busy) return;
    if (_isReel && _bytes == null) {
      setState(() => _error = 'Choose a video before publishing your reel.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      await GCContentBackend.createContent(
        contentType: widget.contentType,
        caption: _caption.text,
        mediaBytes: _bytes,
        extension: _extension,
        mimeType: _mimeType,
      );
      final draftId = _draftId;
      if (draftId != null) {
        try {
          await GCContentDraftStore.delete(draftId);
        } catch (_) {
          // Publishing must still complete if local draft cleanup fails.
        }
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        final message = error.toString();
        setState(() => _error = message.contains('HandshakeException') || message.contains('SocketException')
            ? 'Connection interrupted. Check your internet and refresh your content before trying again.'
            : 'Could not publish this content. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _contentBg,
      appBar: AppBar(
        backgroundColor: _contentBg,
        title: Text(_isReel ? 'New reel' : 'New post'),
        actions: [
          TextButton(
            onPressed: _busy ? null : _saveDraft,
            child: const Text('Save draft', style: TextStyle(color: _contentAccent)),
          ),
          TextButton(
            onPressed: _busy ? null : _publish,
            child: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Share', style: TextStyle(color: _contentAccent, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(18), children: [
        InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: _busy ? null : _pick,
          child: Container(
            height: 220,
            decoration: BoxDecoration(color: _contentSurface, borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white10)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(_bytes == null ? (_isReel ? Icons.video_library_outlined : Icons.add_photo_alternate_outlined) : Icons.check_circle_outline, size: 42, color: _contentAccent),
              const SizedBox(height: 10),
              Text(_fileName ?? (_isReel ? 'Choose a video' : 'Add a photo'), maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 5),
              Text(_bytes == null ? 'Select from your gallery' : 'Tap to replace · ${(_bytes!.length / (1024 * 1024)).toStringAsFixed(1)} MB', style: const TextStyle(color: Colors.white54, fontSize: 12)),
            ]),
          ),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _caption,
          maxLength: 2200,
          minLines: 3,
          maxLines: 6,
          decoration: InputDecoration(
            hintText: _isReel ? 'Write a caption for your reel…' : 'What would you like to share?',
            filled: true,
            fillColor: _contentSurface,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
          ),
        ),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: Color(0xFFFF8A9A)))),
        const SizedBox(height: 10),
        FilledButton(onPressed: _busy ? null : _publish, style: FilledButton.styleFrom(backgroundColor: _contentPurple, minimumSize: const Size.fromHeight(50)), child: Text(_isReel ? 'Publish reel' : 'Publish post')),
        const SizedBox(height: 12),
        const Text('Only share content you have permission to post. Keep personal information private.', style: TextStyle(color: Colors.white38, fontSize: 11)),
      ]),
    );
  }
}

class GCContentSearchPage extends StatefulWidget {
  final String currentUserId;
  const GCContentSearchPage({super.key, required this.currentUserId});

  @override
  State<GCContentSearchPage> createState() => _GCContentSearchPageState();
}

class _GCContentSearchPageState extends State<GCContentSearchPage> {
  final TextEditingController _controller = TextEditingController();
  String _query = '';
  String _contentType = 'all';
  int _searchKey = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.length < 2) {
      setState(() => _query = '');
      return;
    }
    setState(() {
      _query = value;
      _searchKey++;
    });
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _contentBg,
    appBar: AppBar(
      backgroundColor: _contentBg,
      title: const Text('Explore content'),
    ),
    body: Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _controller,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                hintText: 'Search captions…',
                prefixIcon: const Icon(Icons.search_rounded, color: _contentAccent),
                filled: true,
                fillColor: _contentSurface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            onPressed: _submit,
            style: IconButton.styleFrom(
              backgroundColor: _contentPurple,
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.arrow_forward_rounded),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        child: Row(children: [
          for (final option in const [
            ('all', 'All'),
            ('post', 'Posts'),
            ('reel', 'Reels'),
          ])
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: TextButton(
                  onPressed: _contentType == option.$1
                      ? null
                      : () => setState(() {
                          _contentType = option.$1;
                          if (_query.isNotEmpty) _searchKey++;
                        }),
                  style: TextButton.styleFrom(
                    backgroundColor: _contentType == option.$1
                        ? _contentPurple.withValues(alpha: .28)
                        : _contentSurface,
                    foregroundColor: _contentType == option.$1 ? _contentAccent : Colors.white60,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                  ),
                  child: Text(option.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ),
        ]),
      ),
      Expanded(
        child: _query.length < 2
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(28),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.explore_outlined, color: _contentAccent, size: 48),
                    SizedBox(height: 12),
                    Text('Find posts and Reels', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    SizedBox(height: 6),
                    Text('Search captions using at least two characters.',
                      textAlign: TextAlign.center, style: TextStyle(color: Colors.white54)),
                  ]),
                ),
              )
            : GCContentFeed(
                key: ValueKey('content-search-$_searchKey'),
                contentType: _contentType,
                currentUserId: widget.currentUserId,
                searchQuery: _query,
              ),
      ),
    ]),
  );
}

class GCContentFeed extends StatefulWidget {
  final String contentType;
  final String currentUserId;
  final String? profileId;
  final bool savedOnly;
  final bool isActive;
  final bool followingOnly;
  final String? searchQuery;
  const GCContentFeed({
    super.key,
    required this.contentType,
    required this.currentUserId,
    this.profileId,
    this.savedOnly = false,
    this.isActive = true,
    this.followingOnly = false,
    this.searchQuery,
  });
  @override
  State<GCContentFeed> createState() => _GCContentFeedState();
}

class _GCContentFeedState extends State<GCContentFeed> {
  List<GCContentItem> _items = const [];
  bool _loading = true;
  String? _error;
  final Map<String, double> _reelVisibility = {};
  String? _activeReelId;
  int _loadGeneration = 0;

  void _updateReelVisibility(String id, double fraction) {
    _reelVisibility[id] = fraction;
    String? next;
    var best = 0.10;
    for (final item in _items) {
      if (!item.isReel) continue;
      final visible = _reelVisibility[item.id] ?? 0;
      if (visible > best) { best = visible; next = item.id; }
    }
    if (!widget.isActive) next = null;
    if (next != _activeReelId && mounted) setState(() => _activeReelId = next);
  }

  @override
  void didUpdateWidget(covariant GCContentFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive != widget.isActive && !widget.isActive) {
      _activeReelId = null;
    }
    if (oldWidget.followingOnly != widget.followingOnly ||
        oldWidget.contentType != widget.contentType ||
        oldWidget.profileId != widget.profileId ||
        oldWidget.searchQuery != widget.searchQuery) {
      _reelVisibility.clear();
      _activeReelId = null;
      unawaited(_load());
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final authorIds = widget.followingOnly
          ? await GCSocialBackend.fetchFollowingUserIds()
          : null;
      final rows = widget.savedOnly
          ? await GCContentBackend.fetchSavedPosts()
          : await GCContentBackend.fetchFeed(
              contentType: widget.contentType,
              profileId: widget.profileId,
              authorIds: authorIds,
              searchQuery: widget.searchQuery,
            );
      if (mounted && generation == _loadGeneration) {
        setState(() { _items = rows; _loading = false; });
      }
    } catch (error) {
      if (mounted && generation == _loadGeneration) {
        setState(() { _error = error.toString(); _loading = false; });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Profile feeds are nested in a parent scroll view. Let that parent
    // handle scrolling and size this list to its contents.
    final embedded = widget.profileId != null;
    if (_loading) {
      final loadingList = ListView(
        physics: embedded ? const NeverScrollableScrollPhysics() : const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
        children: const [
          _GCContentCardSkeleton(),
          SizedBox(height: 14),
          _GCContentCardSkeleton(),
          SizedBox(height: 14),
          _GCContentCardSkeleton(),
        ],
      );
      return embedded ? loadingList : RefreshIndicator(onRefresh: _load, child: loadingList);
    }
    if (_error != null) {
      final list = ListView(
        shrinkWrap: embedded,
        physics: embedded ? const NeverScrollableScrollPhysics() : const AlwaysScrollableScrollPhysics(),
        children: [const SizedBox(height: 120), Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Could not load posts. Pull to refresh.\\n$_error', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54))))],
      );
      return embedded ? list : RefreshIndicator(onRefresh: _load, child: list);
    }
    if (_items.isEmpty) {
      final list = ListView(
        shrinkWrap: embedded,
        physics: embedded ? const NeverScrollableScrollPhysics() : const AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(height: 120),
          Icon(Icons.dynamic_feed_outlined, size: 48, color: _contentAccent),
          SizedBox(height: 14),
          Center(child: Text('No posts yet', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
          SizedBox(height: 7),
          Center(child: Text('Share the first post with your GC community.', style: TextStyle(color: Colors.white54))),
        ],
      );
      return embedded ? list : RefreshIndicator(onRefresh: _load, child: list);
    }
    final list = ListView.separated(
      shrinkWrap: embedded,
      physics: embedded ? const NeverScrollableScrollPhysics() : const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      itemCount: _items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 14),
      itemBuilder: (context, index) {
        final item = _items[index];
        return VisibilityDetector(
          key: Key('gc-content-visibility-${item.id}'),
          onVisibilityChanged: (info) => _updateReelVisibility(item.id, info.visibleFraction),
          child: GCContentCard(
            key: ValueKey(item.id),
            item: item,
            currentUserId: widget.currentUserId,
            playReel: widget.isActive && _activeReelId == item.id,
            onChanged: (next) => setState(() => _items[index] = next),
            onDeleted: () => setState(() => _items.removeAt(index)),
          ),
        );
      },
    );
    return embedded ? list : RefreshIndicator(onRefresh: _load, child: list);
  }
}

class _GCContentCardSkeleton extends StatelessWidget {
  const _GCContentCardSkeleton();

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: _contentSurface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: Colors.white.withValues(alpha: .05)),
    ),
    padding: const EdgeInsets.all(14),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const CircleAvatar(radius: 19, backgroundColor: Color(0xFF29223B)),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(height: 11, width: 112, decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(8))),
          const SizedBox(height: 7),
          Container(height: 8, width: 76, decoration: BoxDecoration(color: Colors.white.withValues(alpha: .06), borderRadius: BorderRadius.circular(8))),
        ])),
      ]),
      const SizedBox(height: 14),
      Container(height: 260, decoration: BoxDecoration(color: const Color(0xFF211B35), borderRadius: BorderRadius.circular(12))),
      const SizedBox(height: 14),
      Container(height: 9, width: 180, decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(8))),
      const SizedBox(height: 9),
      Container(height: 9, width: 110, decoration: BoxDecoration(color: Colors.white.withValues(alpha: .06), borderRadius: BorderRadius.circular(8))),
    ]),
  );
}

class GCContentCard extends StatefulWidget {
  final GCContentItem item;
  final String currentUserId;
  final ValueChanged<GCContentItem> onChanged;
  final VoidCallback onDeleted;
  final bool playReel;
  final bool profilePinControls;
  final bool isPinned;
  final VoidCallback? onProfilePinChanged;
  const GCContentCard({
    super.key,
    required this.item,
    required this.currentUserId,
    required this.onChanged,
    required this.onDeleted,
    this.playReel = false,
    this.profilePinControls = false,
    this.isPinned = false,
    this.onProfilePinChanged,
  });
  @override
  State<GCContentCard> createState() => _GCContentCardState();
}

class _GCContentCardState extends State<GCContentCard> with AutomaticKeepAliveClientMixin<GCContentCard> {
  late GCContentItem _item;
  bool _likeInProgress = false;
  late bool _isPinned;

  @override
  bool get wantKeepAlive => _item.isReel;

  @override
  void initState() {
    // AutomaticKeepAliveClientMixin may read wantKeepAlive during super.initState.
    // Initialise _item first so that getter never touches an uninitialised late field.
    _item = widget.item;
    _isPinned = widget.isPinned;
    super.initState();
  }

  @override
  void didUpdateWidget(covariant GCContentCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) _item = widget.item;
    if (oldWidget.isPinned != widget.isPinned) _isPinned = widget.isPinned;
  }

  void _update({bool? liked, bool? bookmarked, int? likes, int? comments}) {
    final old = _item;
    final next = GCContentItem(
      id: old.id, userId: old.userId, contentType: old.contentType, caption: old.caption,
      mediaPath: old.mediaPath, mediaMimeType: old.mediaMimeType, createdAt: old.createdAt,
      username: old.username, fullName: old.fullName, avatarUrl: old.avatarUrl,
      likeCount: likes ?? old.likeCount, commentCount: comments ?? old.commentCount,
      likedByMe: liked ?? old.likedByMe, bookmarkedByMe: bookmarked ?? old.bookmarkedByMe,
    );
    setState(() => _item = next);
    widget.onChanged(next);
  }

  Future<void> _like() async {
    if (_likeInProgress) return;
    setState(() => _likeInProgress = true);
    final wasLiked = _item.likedByMe;
    _update(liked: !wasLiked, likes: (_item.likeCount + (wasLiked ? -1 : 1)).clamp(0, 1 << 30));
    try { await GCContentBackend.toggleLike(_item.id, liked: wasLiked); }
    catch (_) {
      _update(liked: wasLiked, likes: (_item.likeCount + (wasLiked ? 1 : -1)).clamp(0, 1 << 30));
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not update like.')));
    } finally {
      if (mounted) setState(() => _likeInProgress = false);
    }
  }

  Future<void> _bookmark() async {
    final wasSaved = _item.bookmarkedByMe;
    _update(bookmarked: !wasSaved);
    try { await GCContentBackend.toggleBookmark(_item.id, bookmarked: wasSaved); }
    catch (_) {
      _update(bookmarked: wasSaved);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not update bookmark.')));
    }
  }

  Future<void> _comments() async {
    await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => GCCommentsPage(item: _item)));
    if (mounted) {
      final rows = await GCContentBackend.fetchComments(_item.id);
      if (mounted) _update(comments: rows.length);
    }
  }

  Future<void> _muteAuthor() async {
    try {
      await GCSocialBackend.muteUser(_item.userId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('@${_item.username} has been muted. Their posts and Stories will be hidden from your feeds.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not mute this account: $error')),
      );
    }
  }

  Future<void> _reportPost() async {
    await showGCReportDialog(
      context,
      targetUserId: _item.userId,
      postId: _item.id,
      title: 'Report post',
    );
  }

  Future<void> _showOwnPostActions() async {
    if (!widget.profilePinControls) {
      await _delete();
      return;
    }
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: _contentSurface,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                _isPinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
                color: _contentAccent,
              ),
              title: Text(_isPinned ? 'Unpin from profile' : 'Pin to profile'),
              subtitle: const Text('Up to three posts or Reels can be pinned.'),
              onTap: () => Navigator.of(sheetContext).pop(_isPinned ? 'unpin' : 'pin'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: Color(0xFFFF8A9A)),
              title: const Text('Delete post', style: TextStyle(color: Color(0xFFFF8A9A))),
              onTap: () => Navigator.of(sheetContext).pop('delete'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'delete') {
      await _delete();
      return;
    }
    try {
      if (action == 'pin') {
        await GCContentBackend.pinProfilePost(_item.id);
      } else if (action == 'unpin') {
        await GCContentBackend.unpinProfilePost(_item.id);
      }
      if (!mounted) return;
      setState(() => _isPinned = action == 'pin');
      widget.onProfilePinChanged?.call();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(action == 'pin' ? 'Post pinned to your profile.' : 'Post unpinned.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update profile pin: $error')),
      );
    }
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: _contentSurface,
        title: const Text('Delete this post?'),
        content: const Text('This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete', style: TextStyle(color: Color(0xFFFF8A9A)))),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      await GCContentBackend.deleteContent(_item);
      if (mounted) widget.onDeleted();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not delete: $error')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Container(
      decoration: BoxDecoration(color: _contentSurface, borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white.withValues(alpha: .05))),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ListTile(
          leading: CircleAvatar(backgroundColor: const Color(0xFF29223B), backgroundImage: _item.avatarUrl == null ? null : NetworkImage(_item.avatarUrl!), child: _item.avatarUrl == null ? const Icon(Icons.person_outline, color: _contentAccent) : null),
          title: Text(_item.fullName, style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text('@${_item.username}', style: const TextStyle(color: _contentAccent, fontSize: 12)),
          trailing: _item.userId == widget.currentUserId
              ? null
              : PopupMenuButton<String>(
                  tooltip: 'Post options',
                  onSelected: (value) {
                    if (value == 'mute') _muteAuthor();
                    if (value == 'report') _reportPost();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem<String>(
                      value: 'mute',
                      child: Row(children: [
                        Icon(Icons.volume_off_outlined, size: 19),
                        SizedBox(width: 10),
                        Text('Mute account'),
                      ]),
                    ),
                    PopupMenuItem<String>(
                      value: 'report',
                      child: Row(children: [
                        Icon(Icons.flag_outlined, size: 19, color: Color(0xFFFFC46B)),
                        SizedBox(width: 10),
                        Text('Report post'),
                      ]),
                    ),
                  ],
                ),
          onLongPress: _item.userId == widget.currentUserId ? _showOwnPostActions : null,
        ),
        if (_item.mediaPath != null)
          _item.isReel
              ? SizedBox(height: 420, child: _GCReelPlayer(item: _item, isActive: widget.playReel))
              : _GCPostMedia(path: _item.mediaPath!),
        if (_item.caption.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(14, 12, 14, 4), child: Text(_item.caption, style: const TextStyle(height: 1.45))),
        Padding(padding: const EdgeInsets.fromLTRB(4, 2, 4, 4), child: Row(children: [
          IconButton(onPressed: _like, icon: Icon(_item.likedByMe ? Icons.favorite : Icons.favorite_border, color: _item.likedByMe ? const Color(0xFFFF7298) : Colors.white70)),
          Text(_item.likeCount.toString(), style: const TextStyle(color: Colors.white60, fontSize: 12)),
          IconButton(onPressed: _comments, icon: const Icon(Icons.mode_comment_outlined, color: Colors.white70)),
          Text(_item.commentCount.toString(), style: const TextStyle(color: Colors.white60, fontSize: 12)),
          IconButton(onPressed: () async { await Clipboard.setData(ClipboardData(text: _item.caption)); if (!context.mounted) return; ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Caption copied.'))); }, icon: const Icon(Icons.send_outlined, color: Colors.white70)),
          const Spacer(),
          IconButton(onPressed: _bookmark, icon: Icon(_item.bookmarkedByMe ? Icons.bookmark : Icons.bookmark_border, color: _item.bookmarkedByMe ? _contentAccent : Colors.white70)),
        ])),
      ]),
    );
  }
}

class _GCPostMedia extends StatefulWidget {
  final String path;
  const _GCPostMedia({required this.path});
  @override
  State<_GCPostMedia> createState() => _GCPostMediaState();
}

class _GCPostMediaState extends State<_GCPostMedia> {
  String? _url;
  File? _file;
  bool _loading = true;
  int _attempts = 0;

  @override
  void initState() { super.initState(); unawaited(_load()); }

  Future<void> _load() async {
    try {
      final cached = await GCContentBackend.existingCachedMediaFile(widget.path, reel: false);
      if (cached != null) {
        if (mounted) setState(() { _file = cached; _loading = false; });
        return;
      }
      final url = await GCContentBackend.createMediaUrl(widget.path, reel: false);
      if (mounted) setState(() { _url = url; _loading = false; });
      // Render from the network immediately; persist the image in the
      // background so the next launch can show it without a connection.
      unawaited(GCContentBackend.cachedMediaFile(widget.path, reel: false));
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _retry() async {
    if (_loading || _attempts >= 2) return;
    setState(() { _loading = true; _attempts++; _url = null; _file = null; });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SizedBox(height: 230, child: Center(child: CircularProgressIndicator()));
    final file = _file;
    final url = _url;
    if (file == null && url == null) {
      return SizedBox(height: 230, child: Center(child: TextButton.icon(onPressed: _retry, icon: const Icon(Icons.refresh), label: const Text('Reload image'))));
    }
    // Keep the source image's natural shape. The height cap prevents extreme
    // panoramas or very tall photos from dominating the entire feed card.
    final maxHeight = MediaQuery.sizeOf(context).height * .72;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: file != null
          ? Image.file(file, width: double.infinity, fit: BoxFit.contain)
          : Image.network(url!, width: double.infinity, fit: BoxFit.contain,
              errorBuilder: (_, _, _) => SizedBox(
                height: 230,
                child: Center(child: TextButton.icon(
                  onPressed: _retry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Reload image'),
                )),
              )),
    );
  }
}

class GCCommentsPage extends StatefulWidget {
  final GCContentItem item;
  const GCCommentsPage({super.key, required this.item});
  @override
  State<GCCommentsPage> createState() => _GCCommentsPageState();
}

class _GCCommentsPageState extends State<GCCommentsPage> {
  final _controller = TextEditingController();
  List<GCContentComment> _comments = const [];
  bool _loading = true;
  bool _sending = false;
  String? _error;

  @override
  void initState() { super.initState(); unawaited(_load()); }

  Future<void> _load() async {
    try {
      final rows = await GCContentBackend.fetchComments(widget.item.id);
      if (mounted) setState(() { _comments = rows; _error = null; });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _send() async {
    if (_sending) return;
    setState(() => _sending = true);
    try {
      await GCContentBackend.addComment(widget.item.id, _controller.text);
      _controller.clear();
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  void dispose() { _controller.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _contentBg,
      appBar: AppBar(backgroundColor: _contentBg, title: const Text('Comments')),
      body: Column(children: [
        Expanded(child: _loading
            ? ListView.builder(padding: const EdgeInsets.all(14), itemCount: 6, itemBuilder: (_, _) => Container(height: 58, margin: const EdgeInsets.only(bottom: 8), decoration: BoxDecoration(color: _contentSurface, borderRadius: BorderRadius.circular(14))))
            : _comments.isEmpty
                ? const Center(child: Text('No comments yet. Start the conversation.', style: TextStyle(color: Colors.white54)))
                : ListView.builder(itemCount: _comments.length, itemBuilder: (context, index) {
                    final comment = _comments[index];
                    return ListTile(
                      leading: CircleAvatar(backgroundImage: comment.avatarUrl == null ? null : NetworkImage(comment.avatarUrl!), child: comment.avatarUrl == null ? const Icon(Icons.person_outline) : null),
                      title: Text(comment.fullName, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(comment.body),
                    );
                  })),
        if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: const TextStyle(color: Color(0xFFFF8A9A)))),
        SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 12), child: Row(children: [
          Expanded(child: TextField(controller: _controller, maxLength: 1000, decoration: InputDecoration(hintText: 'Add a comment…', counterText: '', filled: true, fillColor: _contentSurface, border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none)))),
          IconButton(onPressed: _sending ? null : _send, icon: const Icon(Icons.send_rounded, color: _contentAccent)),
        ]))),
      ]),
    );
  }
}

class GCProfileContent extends StatefulWidget {
  final String profileId;
  final String currentUserId;
  const GCProfileContent({super.key, required this.profileId, required this.currentUserId});

  @override
  State<GCProfileContent> createState() => _GCProfileContentState();
}

class _GCProfileContentState extends State<GCProfileContent> {
  late Future<({List<GCContentItem> items, Map<String, int> pinnedPositions})> _content;

  @override
  void initState() {
    super.initState();
    _content = _loadProfileContent();
  }

  Future<({List<GCContentItem> items, Map<String, int> pinnedPositions})> _loadProfileContent() async {
    final items = (await GCContentBackend.fetchFeed(
      contentType: 'all',
      profileId: widget.profileId,
      limit: 60,
    )).toList();
    Map<String, int> pins = {};
    try {
      pins = await GCContentBackend.fetchProfilePinnedPostPositions(widget.profileId);
    } catch (_) {
      // The post grid remains usable if the optional pin migration is not applied yet.
    }
    items.sort((a, b) {
      final aPosition = pins[a.id];
      final bPosition = pins[b.id];
      if (aPosition != null && bPosition != null) return aPosition.compareTo(bPosition);
      if (aPosition != null) return -1;
      if (bPosition != null) return 1;
      return b.createdAt.compareTo(a.createdAt);
    });
    return (items: items, pinnedPositions: pins);
  }

  void _refreshProfileContent() {
    if (!mounted) return;
    setState(() => _content = _loadProfileContent());
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<({List<GCContentItem> items, Map<String, int> pinnedPositions})>(
      future: _content,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 26),
            child: Column(children: [
              _GCProfileGridSkeleton(),
              SizedBox(height: 12),
              _GCProfileGridSkeleton(),
            ]),
          );
        }
        if (snapshot.hasError) {
          return Padding(
            padding: const EdgeInsets.all(20),
            child: Text('Could not load this profile’s posts: ${snapshot.error}',
              style: const TextStyle(color: Colors.white54)),
          );
        }
        final content = snapshot.data;
        final items = content?.items ?? const <GCContentItem>[];
        final pinnedPositions = content?.pinnedPositions ?? const <String, int>{};
        if (items.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 42),
            child: Center(child: Text('No posts or reels yet', style: TextStyle(color: Colors.white54))),
          );
        }
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.only(top: 8),
          itemCount: items.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            crossAxisSpacing: 3,
            mainAxisSpacing: 3,
            childAspectRatio: 0.82,
          ),
          itemBuilder: (context, index) {
            final item = items[index];
            final isPinned = pinnedPositions.containsKey(item.id);
            return _GCProfileGridTile(
              item: item,
              isPinned: isPinned,
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => GCContentDetailPage(
                  item: item,
                  currentUserId: widget.currentUserId,
                  isPinned: isPinned,
                  profilePinControls: widget.profileId == widget.currentUserId,
                  onProfilePinChanged: _refreshProfileContent,
                ),
              )),
            );
          },
        );
      },
    );
  }
}

class _GCProfileGridSkeleton extends StatelessWidget {
  const _GCProfileGridSkeleton();

  @override
  Widget build(BuildContext context) => Row(
    children: List.generate(3, (_) => Expanded(
      child: Container(
        height: 112,
        margin: const EdgeInsets.all(2),
        decoration: BoxDecoration(color: _contentSurface, borderRadius: BorderRadius.circular(7)),
      ),
    )),
  );
}

class _GCProfileGridTile extends StatelessWidget {
  final GCContentItem item;
  final bool isPinned;
  final VoidCallback onTap;
  const _GCProfileGridTile({
    required this.item,
    required this.onTap,
    this.isPinned = false,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Stack(fit: StackFit.expand, children: [
        Container(
          color: const Color(0xFF211B35),
          child: item.isReel
              ? const Center(child: Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 38))
              : item.mediaPath == null
                  ? const Center(child: Icon(Icons.text_snippet_outlined, color: _contentAccent, size: 30))
                  : FutureBuilder<String>(
                      future: GCContentBackend.createMediaUrl(item.mediaPath!, reel: false),
                      builder: (context, snapshot) => snapshot.hasData
                          ? Image.network(snapshot.data!, fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const Center(child: Icon(Icons.image_not_supported_outlined)))
                          : const Center(child: Icon(Icons.image_outlined, color: Colors.white38)),
                    ),
        ),
        if (isPinned)
          const Positioned(
            left: 6,
            top: 6,
            child: Icon(Icons.push_pin_rounded, color: Colors.white, size: 17),
          ),
        if (item.isReel)
          const Positioned(right: 6, top: 6, child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 20)),
        if (item.caption.isNotEmpty)
          const Positioned(left: 5, bottom: 5, child: Icon(Icons.short_text_rounded, color: Colors.white, size: 17)),
      ]),
    );
  }
}

class GCContentDetailPage extends StatelessWidget {
  final GCContentItem item;
  final String currentUserId;
  final bool profilePinControls;
  final bool isPinned;
  final VoidCallback? onProfilePinChanged;
  const GCContentDetailPage({
    super.key,
    required this.item,
    required this.currentUserId,
    this.profilePinControls = false,
    this.isPinned = false,
    this.onProfilePinChanged,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _contentBg,
    appBar: AppBar(backgroundColor: _contentBg, title: Text(item.isReel ? 'Reel' : 'Post')),
    body: ListView(
      padding: const EdgeInsets.all(14),
      children: [
        GCContentCard(
          item: item,
          currentUserId: currentUserId,
          onChanged: (_) {},
          onDeleted: () => Navigator.of(context).pop(),
          playReel: true,
          profilePinControls: profilePinControls,
          isPinned: isPinned,
          onProfilePinChanged: onProfilePinChanged,
        ),
      ],
    ),
  );
}

class GCReelsFeed extends StatefulWidget {
  final String currentUserId;
  final bool isActive;
  final bool followingOnly;
  const GCReelsFeed({
    super.key,
    required this.currentUserId,
    this.isActive = true,
    this.followingOnly = false,
  });
  @override
  State<GCReelsFeed> createState() => _GCReelsFeedState();
}

class _GCReelsFeedState extends State<GCReelsFeed> {
  List<GCContentItem> _reels = const [];
  bool _loading = true;
  String? _error;
  int _activeIndex = 0;
  int _loadGeneration = 0;

  @override
  void initState() { super.initState(); unawaited(_load()); }

  @override
  void didUpdateWidget(covariant GCReelsFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.followingOnly != widget.followingOnly) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    if (mounted) {
      setState(() {
        // Keep the current reel visible while a pull-to-refresh request runs.
        _loading = _reels.isEmpty;
        _error = null;
      });
    }
    try {
      final authorIds = widget.followingOnly
          ? await GCSocialBackend.fetchFollowingUserIds()
          : null;
      final rows = await GCContentBackend.fetchFeed(
        contentType: 'reel',
        authorIds: authorIds,
      );
      if (mounted && generation == _loadGeneration) {
        setState(() { _reels = rows; _error = null; });
      }
    } catch (error) {
      if (mounted && generation == _loadGeneration) {
        setState(() => _error = error.toString());
      }
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return ListView(padding: const EdgeInsets.all(14), children: const [_GCContentCardSkeleton(), SizedBox(height: 14), _GCContentCardSkeleton()]);
    if (_error != null) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Could not load reels.\n$_error', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54))));
    if (_reels.isEmpty) {
      return const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.video_collection_outlined, size: 52, color: _contentAccent),
        SizedBox(height: 14),
        Text('No reels yet', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
        SizedBox(height: 6),
        Text('Short videos shared on GC will appear here.', style: TextStyle(color: Colors.white54)),
      ]));
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: PageView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        scrollDirection: Axis.vertical,
        itemCount: _reels.length,
        onPageChanged: (index) => setState(() => _activeIndex = index),
        itemBuilder: (context, index) => _GCReelPlayer(
          item: _reels[index],
          isActive: widget.isActive && index == _activeIndex,
        ),
      ),
    );
  }
}

class _GCReelPlayer extends StatefulWidget {
  final GCContentItem item;
  final bool isActive;
  const _GCReelPlayer({required this.item, required this.isActive});
  @override
  State<_GCReelPlayer> createState() => _GCReelPlayerState();
}

class _GCReelPlayerState extends State<_GCReelPlayer> {
  VideoPlayerController? _controller;
  String? _error;
  late bool _liked;
  late int _likes;
  bool _completed = false;
  bool _muted = true;
  bool _initializing = false;

  @override
  void initState() {
    super.initState();
    _liked = widget.item.likedByMe;
    _likes = widget.item.likeCount;
    if (widget.isActive) unawaited(_init());
  }

  @override
  void didUpdateWidget(covariant _GCReelPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive != widget.isActive) {
      final player = _controller;
      if (!widget.isActive) {
        if (player != null) unawaited(player.pause());
      } else if (player == null) {
        unawaited(_init());
      } else if (!_completed) {
        unawaited(player.play());
      }
    }
  }

  Future<void> _toggleLike() async {
    final previous = _liked;
    setState(() { _liked = !_liked; _likes = (_likes + (previous ? -1 : 1)).clamp(0, 1 << 30); });
    try {
      await GCContentBackend.toggleLike(widget.item.id, liked: previous);
    } catch (_) {
      if (mounted) setState(() { _liked = previous; _likes = (_likes + (previous ? 1 : -1)).clamp(0, 1 << 30); });
    }
  }

  Future<void> _openComments() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => GCCommentsPage(item: widget.item)),
    );
  }

  Future<void> _share() async {
    await Clipboard.setData(ClipboardData(text: widget.item.caption));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Reel caption copied.')));
  }

  Future<void> _init() async {
    if (_initializing || _controller != null) return;
    _initializing = true;
    try {
      final cached = await GCContentBackend.existingCachedMediaFile(widget.item.mediaPath!, reel: true);
      final controller = cached != null
          ? VideoPlayerController.file(cached)
          : VideoPlayerController.networkUrl(Uri.parse(
              await GCContentBackend.createMediaUrl(widget.item.mediaPath!, reel: true),
            ));
      _controller = controller;
      await controller.initialize();
      await controller.setLooping(false);
      await controller.setVolume(0);
      controller.addListener(_watchPlayback);
      if (cached == null) {
        // Cache this reel in the background while it streams, so it can be
        // replayed offline after the first successful online viewing.
        unawaited(GCContentBackend.cachedMediaFile(widget.item.mediaPath!, reel: true));
      }
      if (mounted) {
        setState(() {});
        if (widget.isActive) await controller.play();
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      _initializing = false;
    }
  }

  void _watchPlayback() {
    final controller = _controller;
    if (controller == null || !mounted) return;
    final value = controller.value;
    if (value.isInitialized && value.duration > Duration.zero &&
        value.position >= value.duration && !_completed) {
      _completed = true;
      unawaited(_pauseCompletedPlayback(controller));
    }
  }

  Future<void> _pauseCompletedPlayback(VideoPlayerController controller) async {
    await controller.pause();
    if (mounted) setState(() {});
  }

  Future<void> _toggleSound() async {
    final player = _controller;
    if (player == null || !player.value.isInitialized) return;
    final nextMuted = !_muted;
    await player.setVolume(nextMuted ? 0 : 1);
    if (mounted) setState(() => _muted = nextMuted);
  }

  Future<void> _playOrRewatch() async {
    final player = _controller;
    if (player == null || !player.value.isInitialized) return;
    if (_completed) {
      await player.seekTo(Duration.zero);
      if (!mounted) return;
      setState(() => _completed = false);
    }
    await player.play();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller?.removeListener(_watchPlayback);
    _controller?.pause();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null && !widget.isActive) {
      return const ColoredBox(
        color: Color(0xFF211B35),
        child: Center(child: Icon(Icons.video_collection_outlined, size: 42, color: _contentAccent)),
      );
    }
    return Stack(fit: StackFit.expand, children: [
      Container(color: Colors.black, child: controller != null && controller.value.isInitialized
          ? Center(child: AspectRatio(
              aspectRatio: controller.value.aspectRatio > 0 ? controller.value.aspectRatio : 9 / 16,
              child: VideoPlayer(controller),
            ))
          : Center(child: _error == null ? const CircularProgressIndicator() : Text('Video unavailable\n$_error', textAlign: TextAlign.center))),
      if (widget.isActive && controller != null && controller.value.isInitialized && !_completed)
        Positioned.fill(child: GestureDetector(onTap: () {
          if (controller.value.isPlaying) {
            controller.pause();
            setState(() {});
          } else {
            unawaited(_playOrRewatch());
          }
        }, child: const ColoredBox(color: Colors.transparent))),
      if (widget.isActive && controller != null && controller.value.isInitialized && !controller.value.isPlaying)
        Positioned.fill(child: Center(child: FilledButton.icon(
          onPressed: _playOrRewatch,
          icon: Icon(_completed ? Icons.replay_rounded : Icons.play_arrow_rounded),
          label: Text(_completed ? 'Rewatch' : 'Play reel'),
          style: FilledButton.styleFrom(backgroundColor: Colors.black.withValues(alpha: .65)),
        ))),
      Positioned(left: 16, right: 78, bottom: 24, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('@${widget.item.username}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, shadows: [Shadow(color: Colors.black, blurRadius: 6)])),
        if (widget.item.caption.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 7), child: Text(widget.item.caption, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(shadows: [Shadow(color: Colors.black, blurRadius: 6)]))),
      ])),
      Positioned(right: 10, bottom: 28, child: Column(children: [
        IconButton(tooltip: _muted ? 'Turn sound on' : 'Mute reel', onPressed: _toggleSound, icon: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, color: Colors.white, size: 27)),
        const SizedBox(height: 8),
        IconButton(onPressed: _toggleLike, icon: Icon(_liked ? Icons.favorite : Icons.favorite_border, color: _liked ? const Color(0xFFFF7298) : Colors.white, size: 30)),
        Text(_likes.toString(), style: const TextStyle(fontSize: 11, shadows: [Shadow(color: Colors.black, blurRadius: 5)])),
        const SizedBox(height: 12),
        IconButton(onPressed: _openComments, icon: const Icon(Icons.mode_comment_outlined, color: Colors.white, size: 28)),
        const SizedBox(height: 12),
        IconButton(onPressed: _share, icon: const Icon(Icons.send_outlined, color: Colors.white, size: 28)),
      ])),
    ]);
  }
}
