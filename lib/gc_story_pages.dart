import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'gc_image_editor.dart';
import 'gc_media_picker.dart';
import 'gc_profile.dart';
import 'gc_story_backend.dart';
import 'gc_story_studio.dart';
import 'gc_safety_pages.dart';
import 'gc_social_backend.dart';

const _storyBackground = Color(0xFF080811);
const _storySurface = Color(0xFF171625);
const _storyLilac = Color(0xFFD8B4FE);
const _storyPurple = Color(0xFF8B5CF6);

class GCStoryGroup {
  final String userId;
  final String username;
  final String fullName;
  final String? avatarUrl;
  final List<GCStoryItem> stories;
  final String? title;

  const GCStoryGroup({
    required this.userId,
    required this.username,
    required this.fullName,
    required this.avatarUrl,
    required this.stories,
    this.title,
  });

  bool get hasUnseen => stories.any((story) => !story.viewedByMe);
}

class GCStoriesStrip extends StatefulWidget {
  final String currentUserId;
  const GCStoriesStrip({super.key, required this.currentUserId});

  @override
  State<GCStoriesStrip> createState() => _GCStoriesStripState();
}

class _GCStoriesStripState extends State<GCStoriesStrip> {
  List<GCStoryGroup> _groups = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final rows = await GCStoryBackend.fetchStories();
      final byUser = <String, List<GCStoryItem>>{};
      for (final story in rows) {
        byUser.putIfAbsent(story.userId, () => <GCStoryItem>[]).add(story);
      }
      final groups = byUser.entries.map((entry) {
        final stories = entry.value..sort((a, b) => a.createdAt.compareTo(b.createdAt));
        final first = stories.first;
        return GCStoryGroup(
          userId: first.userId,
          username: first.username,
          fullName: first.fullName,
          avatarUrl: first.avatarUrl,
          stories: stories,
        );
      }).toList();
      groups.sort((a, b) {
        if (a.userId == widget.currentUserId) return -1;
        if (b.userId == widget.currentUserId) return 1;
        final aUnseen = a.hasUnseen ? 0 : 1;
        final bUnseen = b.hasUnseen ? 0 : 1;
        if (aUnseen != bUnseen) return aUnseen.compareTo(bUnseen);
        return b.stories.last.createdAt.compareTo(a.stories.last.createdAt);
      });
      if (mounted) setState(() { _groups = groups; _loading = false; _error = null; });
    } catch (error) {
      if (mounted) setState(() { _loading = false; _error = error.toString(); });
    }
  }

  Future<void> _createStory() async {
    final selected = await Navigator.of(context).push<List<GCMediaSelection>>(
      MaterialPageRoute(builder: (_) => const GCMediaPickerPage(
        kind: GCMediaPickerKind.all,
        maxSelection: 10,
        title: 'Create a story',
      )),
    );
    if (selected == null || selected.isEmpty || !mounted) return;
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => GCStoryStudioPage(media: selected)),
    );
    if (created == true && mounted) await _load();
  }

  Future<void> _openGroup(int index) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => GCStoryViewerPage(
        groups: _groups,
        initialGroupIndex: index,
        initialStoryIndex: _groups[index].stories.indexWhere((story) => !story.viewedByMe) < 0
            ? 0
            : _groups[index].stories.indexWhere((story) => !story.viewedByMe),
        currentUserId: widget.currentUserId,
      )),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final ownGroup = _groups.indexWhere((group) => group.userId == widget.currentUserId);
    final otherGroups = _groups.where((group) => group.userId != widget.currentUserId).toList(growable: false);
    return SizedBox(
      height: 136,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 7, 18, 6),
          child: Row(children: [
            const Text('Stories', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            const Spacer(),
            IconButton(
              tooltip: _error == null ? 'Refresh stories' : 'Retry loading Stories',
              visualDensity: VisualDensity.compact,
              onPressed: _loading ? null : _load,
              icon: _loading
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: _storyLilac))
                  : const Icon(Icons.refresh_rounded, size: 18, color: _storyLilac),
            ),
          ]),
        ),
        Expanded(
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            itemCount: otherGroups.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                final own = ownGroup >= 0 ? _groups[ownGroup] : null;
                return _StoryBubble(
                  label: 'Your story',
                  avatarUrl: own?.avatarUrl,
                  initials: own?.fullName.isNotEmpty == true ? own!.fullName[0].toUpperCase() : 'Y',
                  isOwn: true,
                  hasUnseen: own?.hasUnseen ?? false,
                  onTap: own == null ? _createStory : () => _openGroup(ownGroup),
                  onAdd: _createStory,
                );
              }
              final group = otherGroups[index - 1];
              return _StoryBubble(
                label: group.username,
                avatarUrl: group.avatarUrl,
                initials: group.fullName.isNotEmpty ? group.fullName[0].toUpperCase() : 'G',
                hasUnseen: group.hasUnseen,
                onTap: () {
                  final actualIndex = _groups.indexWhere((item) => item.userId == group.userId);
                  if (actualIndex >= 0) _openGroup(actualIndex);
                },
              );
            },
          ),
        ),
        if (_loading && _groups.isEmpty)
          const LinearProgressIndicator(minHeight: 1, color: _storyPurple, backgroundColor: Colors.transparent),
      ]),
    );
  }
}

class _StoryBubble extends StatelessWidget {
  final String label;
  final String? avatarUrl;
  final String initials;
  final bool isOwn;
  final bool hasUnseen;
  final VoidCallback onTap;
  final VoidCallback? onAdd;

  const _StoryBubble({
    required this.label,
    required this.avatarUrl,
    required this.initials,
    required this.onTap,
    this.isOwn = false,
    this.hasUnseen = false,
    this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    final ring = hasUnseen
        ? const [Color(0xFFFF65B8), Color(0xFF8B5CF6), Color(0xFF54D8C8)]
        : const [Color(0xFF655B76), Color(0xFF3E374B)];
    return SizedBox(
      width: 76,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Column(children: [
          GestureDetector(
            onTap: onTap,
            child: Stack(children: [
              Container(
                width: 62,
                height: 62,
                padding: const EdgeInsets.all(2.7),
                decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: ring)),
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: _storyBackground),
                  child: CircleAvatar(
                    backgroundColor: const Color(0xFF29223B),
                    backgroundImage: avatarUrl == null || avatarUrl!.isEmpty ? null : NetworkImage(avatarUrl!),
                    child: avatarUrl == null || avatarUrl!.isEmpty
                        ? Text(initials, style: const TextStyle(color: _storyLilac, fontWeight: FontWeight.w800))
                        : null,
                  ),
                ),
              ),
              if (isOwn)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: GestureDetector(
                    onTap: onAdd,
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: _storyPurple,
                        shape: BoxShape.circle,
                        border: Border.all(color: _storyBackground, width: 2),
                      ),
                      child: const Icon(Icons.add_rounded, color: Colors.white, size: 16),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 5),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10.5, color: hasUnseen ? Colors.white : Colors.white60)),
        ]),
      ),
    );
  }
}

class GCStoryHighlightsStrip extends StatefulWidget {
  final GCProfile profile;
  final String currentUserId;

  const GCStoryHighlightsStrip({
    super.key,
    required this.profile,
    required this.currentUserId,
  });

  @override
  State<GCStoryHighlightsStrip> createState() => _GCStoryHighlightsStripState();
}

class _GCStoryHighlightsStripState extends State<GCStoryHighlightsStrip> {
  List<GCStoryHighlight> _highlights = const [];
  bool _loading = true;
  String? _error;

  bool get _canManage => widget.profile.id == widget.currentUserId;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final rows = await GCStoryBackend.fetchHighlights(widget.profile.id);
      if (!mounted) return;
      setState(() {
        _highlights = rows;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _create() async {
    try {
      final archive = await GCStoryBackend.fetchOwnStoryArchive();
      if (!mounted) return;
      if (archive.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Your Story archive is empty. Share a Story first.')),
        );
        return;
      }
      final created = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => GCStoryHighlightEditorPage(archive: archive)),
      );
      if (created == true && mounted) await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open your Story archive: $error')),
      );
    }
  }

  Future<void> _open(GCStoryHighlight highlight) async {
    if (highlight.stories.isEmpty) return;
    final group = GCStoryGroup(
      userId: widget.profile.id,
      username: widget.profile.username,
      fullName: widget.profile.fullName,
      avatarUrl: widget.profile.avatarUrl,
      stories: highlight.stories,
      title: highlight.title,
    );
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => GCStoryViewerPage(
        groups: [group],
        initialGroupIndex: 0,
        initialStoryIndex: 0,
        currentUserId: widget.currentUserId,
      )),
    );
    if (mounted && _canManage) await _load();
  }

  Future<void> _delete(GCStoryHighlight highlight) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _storySurface,
        title: const Text('Delete this Highlight?'),
        content: const Text('The Highlight will be removed from your profile. Its original Stories remain in your archive until you delete them or they are cleaned up.'),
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
      await GCStoryBackend.deleteHighlight(highlight.id);
      if (mounted) setState(() => _highlights = _highlights.where((item) => item.id != highlight.id).toList());
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not delete Highlight: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_canManage && !_loading && _highlights.isEmpty) return const SizedBox.shrink();
    if (_loading && !_canManage && _highlights.isEmpty) return const SizedBox(height: 8);
    return SizedBox(
      height: 112,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 4, 2, 6),
          child: Row(children: [
            const Text('Highlights', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
            const Spacer(),
            if (_error != null)
              IconButton(
                tooltip: 'Refresh Highlights',
                visualDensity: VisualDensity.compact,
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded, size: 17, color: _storyLilac),
              ),
          ]),
        ),
        Expanded(
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              if (_canManage)
                SizedBox(
                  width: 74,
                  child: GestureDetector(
                    onTap: _loading ? null : _create,
                    child: Column(children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _storySurface,
                          border: Border.all(color: _storyLilac.withValues(alpha: .65), width: 1.5),
                        ),
                        child: const Icon(Icons.add_rounded, color: _storyLilac, size: 23),
                      ),
                      const SizedBox(height: 3),
                      const Text('New', style: TextStyle(color: Colors.white70, fontSize: 10.5)),
                    ]),
                  ),
                ),
              for (final highlight in _highlights)
                SizedBox(
                  width: 78,
                  child: GestureDetector(
                    onTap: () => _open(highlight),
                    onLongPress: _canManage ? () => _delete(highlight) : null,
                    child: Column(children: [
                      _GCStoryHighlightCover(highlight: highlight),
                      const SizedBox(height: 5),
                      Text(highlight.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white70, fontSize: 10.5)),
                    ]),
                  ),
                ),
            ],
          ),
        ),
      ]),
    );
  }
}

class _GCStoryArchiveTile extends StatefulWidget {
  final GCStoryItem story;
  final bool selected;
  final VoidCallback? onTap;

  const _GCStoryArchiveTile({
    required this.story,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_GCStoryArchiveTile> createState() => _GCStoryArchiveTileState();
}

class _GCStoryArchiveTileState extends State<_GCStoryArchiveTile> {
  late Future<String> _mediaUrl;

  @override
  void initState() {
    super.initState();
    _mediaUrl = GCStoryBackend.createMediaUrl(widget.story.mediaPath);
  }

  @override
  void didUpdateWidget(covariant _GCStoryArchiveTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.story.mediaPath != widget.story.mediaPath) {
      _mediaUrl = GCStoryBackend.createMediaUrl(widget.story.mediaPath);
    }
  }

  @override
  Widget build(BuildContext context) {
    final story = widget.story;
    final selected = widget.selected;
    return GestureDetector(
      onTap: widget.onTap,
      child: Stack(fit: StackFit.expand, children: [
        FutureBuilder<String>(
          future: _mediaUrl,
          builder: (context, snapshot) => snapshot.hasData
              ? Image.network(snapshot.data!, fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const ColoredBox(color: _storySurface))
              : const ColoredBox(color: _storySurface),
        ),
        if (story.isVideo)
          const Positioned(left: 6, bottom: 6, child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 18)),
        if (selected) const ColoredBox(color: Color(0x553F1A70)),
        Positioned(
          right: 7,
          top: 7,
          child: Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: selected ? _storyPurple : Colors.black45,
              border: Border.all(color: Colors.white, width: 1.2),
            ),
            child: selected
                ? const Icon(Icons.check_rounded, color: Colors.white, size: 17)
                : null,
          ),
        ),
        Positioned(
          left: 6,
          right: 6,
          bottom: 6,
          child: Text(
            story.createdAt.toLocal().toString().substring(0, 10),
            style: const TextStyle(color: Colors.white, fontSize: 10, shadows: [Shadow(color: Colors.black, blurRadius: 4)]),
          ),
        ),
      ]),
    );
  }
}

class _GCStoryHighlightCover extends StatefulWidget {
  final GCStoryHighlight highlight;
  const _GCStoryHighlightCover({required this.highlight});

  @override
  State<_GCStoryHighlightCover> createState() => _GCStoryHighlightCoverState();
}

class _GCStoryHighlightCoverState extends State<_GCStoryHighlightCover> {
  Future<String>? _url;

  @override
  void initState() {
    super.initState();
    _loadUrl();
  }

  @override
  void didUpdateWidget(covariant _GCStoryHighlightCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.highlight.coverStoryId != widget.highlight.coverStoryId) _loadUrl();
  }

  void _loadUrl() {
    final coverId = widget.highlight.coverStoryId;
    final cover = widget.highlight.stories.where((story) => story.id == coverId);
    if (cover.isEmpty) {
      _url = null;
      return;
    }
    _url = GCStoryBackend.createMediaUrl(cover.first.mediaPath);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      padding: const EdgeInsets.all(2),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(colors: [Color(0xFF9B70E8), Color(0xFF4A315D)]),
      ),
      child: ClipOval(
        child: Container(
          color: _storySurface,
          child: _url == null
              ? const Icon(Icons.auto_awesome_rounded, color: _storyLilac)
              : FutureBuilder<String>(
                  future: _url,
                  builder: (context, snapshot) => snapshot.hasData
                      ? Image.network(snapshot.data!, fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const Icon(Icons.auto_awesome_rounded, color: _storyLilac))
                      : const Icon(Icons.auto_awesome_rounded, color: _storyLilac),
                ),
        ),
      ),
    );
  }
}

class GCStoryHighlightEditorPage extends StatefulWidget {
  final List<GCStoryItem> archive;
  const GCStoryHighlightEditorPage({super.key, required this.archive});

  @override
  State<GCStoryHighlightEditorPage> createState() => _GCStoryHighlightEditorPageState();
}

class _GCStoryHighlightEditorPageState extends State<GCStoryHighlightEditorPage> {
  final TextEditingController _title = TextEditingController();
  final Set<String> _selected = {};
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _toggle(GCStoryItem story) {
    setState(() {
      if (_selected.contains(story.id)) {
        _selected.remove(story.id);
      } else if (_selected.length < 20) {
        _selected.add(story.id);
      } else {
        _error = 'A Highlight can contain up to 20 Stories.';
      }
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final title = _title.text.trim();
    if (title.isEmpty || title.length > 24) {
      setState(() => _error = 'Choose a name between 1 and 24 characters.');
      return;
    }
    if (_selected.isEmpty) {
      setState(() => _error = 'Choose at least one Story.');
      return;
    }
    setState(() { _saving = true; _error = null; });
    try {
      await GCStoryBackend.createHighlight(
        title: title,
        storyIds: _selected.toList(growable: false),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not create Highlight: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _storyBackground,
    appBar: AppBar(
      backgroundColor: _storyBackground,
      title: const Text('New Highlight'),
      actions: [
        TextButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Create', style: TextStyle(color: _storyLilac, fontWeight: FontWeight.w800)),
        ),
      ],
    ),
    body: Column(children: [
      Padding(
        padding: const EdgeInsets.all(14),
        child: TextField(
          controller: _title,
          enabled: !_saving,
          maxLength: 24,
          decoration: InputDecoration(
            labelText: 'Highlight name',
            hintText: 'Travel, Moments, Friends…',
            filled: true,
            fillColor: _storySurface,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          const Text('Choose Stories', style: TextStyle(fontWeight: FontWeight.w800)),
          const Spacer(),
          Text('\${_selected.length}/20', style: const TextStyle(color: Colors.white54, fontSize: 11)),
        ]),
      ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(_error!, style: const TextStyle(color: Color(0xFFFF8A9A), fontSize: 12)),
        ),
      const SizedBox(height: 8),
      Expanded(
        child: GridView.builder(
          padding: const EdgeInsets.all(3),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            crossAxisSpacing: 3,
            mainAxisSpacing: 3,
            childAspectRatio: .78,
          ),
          itemCount: widget.archive.length,
          itemBuilder: (context, index) {
            final story = widget.archive[index];
            final selected = _selected.contains(story.id);
            return _GCStoryArchiveTile(
              story: story,
              selected: selected,
              onTap: _saving ? null : () => _toggle(story),
            );
          },
        ),
      ),
    ]),
  );
}

class _GCStoryStroke {
  final int color;
  final double width;
  final List<Offset> points;

  const _GCStoryStroke({
    required this.color,
    required this.width,
    required this.points,
  });

  _GCStoryStroke copyWith({List<Offset>? points}) => _GCStoryStroke(
    color: color,
    width: width,
    points: points ?? this.points,
  );

  Map<String, dynamic> toOverlay() => {
    'type': 'stroke',
    'color': color,
    'width': width,
    'points': points.map((point) => {
      'x': point.dx,
      'y': point.dy,
    }).toList(growable: false),
  };

  factory _GCStoryStroke.fromOverlay(Map<String, dynamic> map) {
    final rawPoints = map['points'] as List<dynamic>? ?? const [];
    final points = rawPoints.map((raw) {
      final point = Map<String, dynamic>.from(raw as Map);
      return Offset(
        ((point['x'] as num?)?.toDouble() ?? 0.5).clamp(0.0, 1.0).toDouble(),
        ((point['y'] as num?)?.toDouble() ?? 0.5).clamp(0.0, 1.0).toDouble(),
      );
    }).toList(growable: false);
    return _GCStoryStroke(
      color: (map['color'] as num?)?.toInt() ?? 0xFFFFFFFF,
      width: (map['width'] as num?)?.toDouble() ?? .012,
      points: points,
    );
  }
}

class _GCStoryStrokePainter extends CustomPainter {
  final List<_GCStoryStroke> strokes;

  const _GCStoryStrokePainter(this.strokes);

  @override
  void paint(Canvas canvas, Size size) {
    for (final stroke in strokes) {
      if (stroke.points.isEmpty) continue;
      final paint = Paint()
        ..color = Color(stroke.color)
        ..strokeWidth = (stroke.width * size.width).clamp(1.5, 18).toDouble()
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final first = Offset(stroke.points.first.dx * size.width, stroke.points.first.dy * size.height);
      if (stroke.points.length == 1) {
        canvas.drawCircle(first, paint.strokeWidth / 2, paint..style = PaintingStyle.fill);
        continue;
      }
      final path = Path()..moveTo(first.dx, first.dy);
      for (final point in stroke.points.skip(1)) {
        path.lineTo(point.dx * size.width, point.dy * size.height);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _GCStoryStrokePainter oldDelegate) => true;
}

class GCStoryComposerPage extends StatefulWidget {
  final List<GCMediaSelection> media;
  const GCStoryComposerPage({super.key, required this.media});

  @override
  State<GCStoryComposerPage> createState() => _GCStoryComposerPageState();
}

class _GCStoryComposerPageState extends State<GCStoryComposerPage> {
  late final List<TextEditingController> _captions;
  final Map<int, Uint8List> _croppedImages = {};
  final Map<int, List<String>> _stickers = {};
  final Map<int, Offset> _textPositions = {};
  final Map<int, List<Offset>> _stickerPositions = {};
  final Map<int, List<_GCStoryStroke>> _strokes = {};
  final Map<int, List<List<_GCStoryStroke>>> _strokeUndo = {};
  final Map<int, List<List<_GCStoryStroke>>> _strokeRedo = {};
  final Map<int, int> _storyTints = {};
  final FocusNode _captionFocus = FocusNode();
  int _index = 0;
  int _textColor = 0xFFFFFFFF;
  int _brushColor = 0xFFFFFFFF;
  double _brushWidth = .012;
  double _textSize = 19;
  bool _textBold = true;
  bool _textBackgroundEnabled = true;
  bool _drawMode = false;
  bool _busy = false;
  int _uploadIndex = 0;
  String? _error;

  GCMediaSelection get _current => widget.media[_index];
  TextEditingController get _caption => _captions[_index];

  @override
  void initState() {
    super.initState();
    _captions = List.generate(widget.media.length, (_) => TextEditingController());
  }

  @override
  void dispose() {
    for (final controller in _captions) {
      controller.dispose();
    }
    _captionFocus.dispose();
    super.dispose();
  }

  Future<void> _cropCurrent() async {
    if (_busy || _current.isVideo) return;
    try {
      final source = _croppedImages[_index] ?? await _current.file.readAsBytes();
      if (!mounted) return;
      final bytes = await Navigator.of(context).push<Uint8List>(
        MaterialPageRoute(builder: (_) => GCImageEditorPage(
          bytes: source,
          aspectRatio: 9 / 16,
          title: 'Crop story',
        )),
      );
      if (bytes != null && mounted) setState(() => _croppedImages[_index] = bytes);
    } catch (_) {
      if (mounted) setState(() => _error = 'GC could not crop that photo.');
    }
  }

  void _addSticker(String value) {
    setState(() {
      final stickers = _stickers.putIfAbsent(_index, () => <String>[]);
      final positions = _stickerPositions.putIfAbsent(_index, () => <Offset>[]);
      stickers.add(value);
      final index = stickers.length - 1;
      positions.add(Offset(
        (0.28 + (index % 3) * 0.22).clamp(0.12, 0.88).toDouble(),
        (0.30 + (index ~/ 3) * 0.13).clamp(0.10, 0.88).toDouble(),
      ));
    });
  }

  Offset _clampStoryPosition(Offset position) => Offset(
    position.dx.clamp(0.06, 0.94).toDouble(),
    position.dy.clamp(0.08, 0.92).toDouble(),
  );

  Offset _normalizedDrawingPoint(Offset point, Size size) => Offset(
    (point.dx / size.width).clamp(0.0, 1.0).toDouble(),
    (point.dy / size.height).clamp(0.0, 1.0).toDouble(),
  );

  void _startStroke(DragStartDetails details, Size size) {
    final strokes = List<_GCStoryStroke>.from(_strokes[_index] ?? const []);
    _strokeUndo.putIfAbsent(_index, () => <List<_GCStoryStroke>>[]).add(List.of(strokes));
    _strokeRedo.putIfAbsent(_index, () => <List<_GCStoryStroke>>[]).clear();
    strokes.add(_GCStoryStroke(
      color: _brushColor,
      width: _brushWidth,
      points: [_normalizedDrawingPoint(details.localPosition, size)],
    ));
    setState(() => _strokes[_index] = strokes);
  }

  void _undoStroke() {
    final history = _strokeUndo[_index];
    if (history == null || history.isEmpty || _busy) return;
    final current = List<_GCStoryStroke>.from(_strokes[_index] ?? const []);
    _strokeRedo.putIfAbsent(_index, () => <List<_GCStoryStroke>>[]).add(current);
    setState(() => _strokes[_index] = history.removeLast());
  }

  void _redoStroke() {
    final history = _strokeRedo[_index];
    if (history == null || history.isEmpty || _busy) return;
    final current = List<_GCStoryStroke>.from(_strokes[_index] ?? const []);
    _strokeUndo.putIfAbsent(_index, () => <List<_GCStoryStroke>>[]).add(current);
    setState(() => _strokes[_index] = history.removeLast());
  }

  void _cycleStoryTint() {
    const tints = <int>[
      0x00000000, 0x334A148C, 0x33AD1457,
      0x333F51B5, 0x3326A69A, 0x33F9A825,
    ];
    final current = _storyTints[_index] ?? tints.first;
    final next = (tints.indexOf(current) + 1) % tints.length;
    setState(() => _storyTints[_index] = tints[next]);
  }

  Future<void> _openStickerPicker() async {
    const stickers = <String>[
      '✨','💜','🌙','🫶','🎉','🌸','❤️','🦋','⭐','☁️','🌷','🍓',
      '🧸','🎧','🪩','💫','🥹','😂','😍','🔥','🪻','🌈','☀️','🖤',
    ];
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: _storySurface,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              const Expanded(child: Text('Stickers', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
              IconButton(onPressed: () => Navigator.pop(sheetContext), icon: const Icon(Icons.close_rounded)),
            ]),
            const SizedBox(height: 8),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: stickers.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 6, mainAxisSpacing: 8, crossAxisSpacing: 8,
              ),
              itemBuilder: (context, index) => InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () {
                  _addSticker(stickers[index]);
                  Navigator.pop(sheetContext);
                },
                child: Center(child: Text(stickers[index], style: const TextStyle(fontSize: 28))),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  void _extendStroke(DragUpdateDetails details, Size size) {
    final strokes = List<_GCStoryStroke>.from(_strokes[_index] ?? const []);
    if (strokes.isEmpty) return;
    final last = strokes.last;
    strokes[strokes.length - 1] = last.copyWith(
      points: [...last.points, _normalizedDrawingPoint(details.localPosition, size)],
    );
    setState(() => _strokes[_index] = strokes);
  }

  Future<void> _publish() async {
    if (_busy) return;
    for (final item in widget.media) {
      if (item.isVideo && item.asset.duration > 60) {
        setState(() => _error = 'Story videos must be 60 seconds or shorter. Trim this video before sharing.');
        return;
      }
    }
    setState(() { _busy = true; _error = null; _uploadIndex = 0; });
    final uploaded = <GCStoryItem>[];
    try {
      for (var i = 0; i < widget.media.length; i++) {
        final media = widget.media[i];
        final cropped = _croppedImages[i];
        final bytes = cropped ?? await media.file.readAsBytes();
        if (bytes.isEmpty || bytes.length > 50 * 1024 * 1024) {
          throw ArgumentError('Each story must be smaller than 50 MB.');
        }
        final caption = _captions[i].text.trim();
        final overlays = <Map<String, dynamic>>[];
        if (caption.isNotEmpty) {
          final position = _textPositions[i] ?? const Offset(0.5, 0.76);
          overlays.add({
            'type': 'text',
            'text': caption,
            'color': _textColor,
            'fontSize': _textSize,
            'bold': _textBold,
            'backgroundColor': _textBackgroundEnabled ? 0x66000000 : 0x00000000,
            'x': position.dx,
            'y': position.dy,
          });
        }
        final stickers = _stickers[i] ?? const <String>[];
        final positions = _stickerPositions[i] ?? const <Offset>[];
        for (var stickerIndex = 0; stickerIndex < stickers.length; stickerIndex++) {
          final position = stickerIndex < positions.length
              ? positions[stickerIndex]
              : const Offset(0.5, 0.35);
          overlays.add({
            'type': 'emoji',
            'text': stickers[stickerIndex],
            'x': position.dx,
            'y': position.dy,
          });
        }
        final tint = _storyTints[i] ?? 0;
        if (tint != 0) overlays.add({'type': 'tint', 'color': tint});
        final strokes = _strokes[i] ?? const <_GCStoryStroke>[];
        overlays.addAll(strokes.map((stroke) => stroke.toOverlay()));
        final story = await GCStoryBackend.createStory(
          bytes: bytes,
          extension: cropped != null ? 'jpg' : media.extension,
          mimeType: cropped != null ? 'image/jpeg' : media.mimeType,
          caption: caption,
          overlays: overlays,
        );
        uploaded.add(story);
        if (mounted) setState(() => _uploadIndex = i + 1);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      // A multi-item story share is all-or-nothing from the user's point of
      // view. Remove already-created items rather than duplicating them when
      // the user retries after a later upload fails.
      for (final story in uploaded.reversed) {
        try {
          await GCStoryBackend.deleteStory(story);
        } catch (_) {}
      }
      if (mounted) setState(() => _error = 'Could not publish the stories. No completed batch was kept. $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    return Scaffold(
      backgroundColor: _storyBackground,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 8, 6),
            child: Row(children: [
              IconButton(
                tooltip: 'Close editor',
                onPressed: _busy ? null : () => Navigator.of(context).pop(false),
                icon: const Icon(Icons.close_rounded),
              ),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Create story', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  Text(
                    widget.media.length > 1
                        ? '${_index + 1} of ${widget.media.length} · 24-hour Story'
                        : '24-hour Story',
                    style: const TextStyle(fontSize: 10, color: Colors.white54),
                  ),
                ]),
              ),
              IconButton(
                tooltip: 'Undo drawing',
                onPressed: _busy || (_strokeUndo[_index]?.isEmpty ?? true) ? null : _undoStroke,
                icon: const Icon(Icons.undo_rounded),
              ),
              IconButton(
                tooltip: 'Redo drawing',
                onPressed: _busy || (_strokeRedo[_index]?.isEmpty ?? true) ? null : _redoStroke,
                icon: const Icon(Icons.redo_rounded),
              ),
              const SizedBox(width: 4),
              FilledButton(
                onPressed: _busy ? null : _publish,
                style: FilledButton.styleFrom(
                  backgroundColor: _storyLilac,
                  foregroundColor: const Color(0xFF1A1026),
                  padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 10),
                ),
                child: _busy
                    ? Text('$_uploadIndex/${widget.media.length}')
                    : const Text('Share', style: TextStyle(fontWeight: FontWeight.w900)),
              ),
            ]),
          ),
          Expanded(
            child: Center(
              child: LayoutBuilder(
                builder: (context, constraints) => ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: screen.width - 24,
                    maxHeight: constraints.maxHeight,
                  ),
                  child: AspectRatio(
                    aspectRatio: 9 / 16,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: LayoutBuilder(
                        builder: (context, canvas) {
                          final textPosition = _textPositions[_index] ?? const Offset(0.5, 0.76);
                          final stickers = _stickers[_index] ?? const <String>[];
                          final stickerPositions = _stickerPositions[_index] ?? const <Offset>[];
                          final strokes = _strokes[_index] ?? const <_GCStoryStroke>[];
                          final tint = _storyTints[_index] ?? 0;
                          return Stack(fit: StackFit.expand, children: [
                            _StoryDraftPreview(
                              key: ValueKey('story-draft-$_index'),
                              media: _current,
                              croppedImage: _croppedImages[_index],
                            ),
                            if (tint != 0)
                              Positioned.fill(child: ColoredBox(color: Color(tint))),
                            if (_caption.text.trim().isNotEmpty)
                              Positioned(
                                left: canvas.maxWidth * textPosition.dx,
                                top: canvas.maxHeight * textPosition.dy,
                                child: FractionalTranslation(
                                  translation: const Offset(-0.5, -0.5),
                                  child: GestureDetector(
                                    onPanUpdate: _busy || _drawMode ? null : (details) {
                                      setState(() {
                                        _textPositions[_index] = _clampStoryPosition(Offset(
                                          textPosition.dx + details.delta.dx / canvas.maxWidth,
                                          textPosition.dy + details.delta.dy / canvas.maxHeight,
                                        ));
                                      });
                                    },
                                    child: Container(
                                      constraints: BoxConstraints(maxWidth: canvas.maxWidth - 32),
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                      decoration: BoxDecoration(
                                        color: _textBackgroundEnabled ? Colors.black.withValues(alpha: .40) : Colors.transparent,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Text(
                                        _caption.text,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: Color(_textColor),
                                          fontSize: _textSize,
                                          fontWeight: _textBold ? FontWeight.w900 : FontWeight.w500,
                                          shadows: const [Shadow(color: Colors.black87, blurRadius: 8)],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            for (var stickerIndex = 0; stickerIndex < stickers.length; stickerIndex++)
                              Positioned(
                                left: canvas.maxWidth * (stickerIndex < stickerPositions.length
                                    ? stickerPositions[stickerIndex].dx : 0.5),
                                top: canvas.maxHeight * (stickerIndex < stickerPositions.length
                                    ? stickerPositions[stickerIndex].dy : 0.35),
                                child: FractionalTranslation(
                                  translation: const Offset(-0.5, -0.5),
                                  child: GestureDetector(
                                    onPanUpdate: _busy || _drawMode ? null : (details) {
                                      setState(() {
                                        final next = [...(_stickerPositions[_index] ?? const <Offset>[])];
                                        while (next.length < stickers.length) {
                                          next.add(const Offset(0.5, 0.35));
                                        }
                                        final current = next[stickerIndex];
                                        next[stickerIndex] = _clampStoryPosition(Offset(
                                          current.dx + details.delta.dx / canvas.maxWidth,
                                          current.dy + details.delta.dy / canvas.maxHeight,
                                        ));
                                        _stickerPositions[_index] = next;
                                      });
                                    },
                                    child: Text(stickers[stickerIndex], style: const TextStyle(fontSize: 36)),
                                  ),
                                ),
                              ),
                            if (strokes.isNotEmpty)
                              Positioned.fill(
                                child: IgnorePointer(child: CustomPaint(painter: _GCStoryStrokePainter(strokes))),
                              ),
                            if (_drawMode)
                              Positioned.fill(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onPanStart: _busy ? null : (details) => _startStroke(details, canvas.biggest),
                                  onPanUpdate: _busy ? null : (details) => _extendStroke(details, canvas.biggest),
                                  child: const SizedBox.expand(),
                                ),
                              ),
                            if (_busy)
                              ColoredBox(
                                color: Colors.black54,
                                child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                                  const CircularProgressIndicator(color: _storyLilac),
                                  const SizedBox(height: 12),
                                  Text('Sharing ${_uploadIndex + 1} of ${widget.media.length}'),
                                ])),
                              ),
                          ]);
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: screen.height * .34),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    _storyTool(Icons.text_fields_rounded, 'Text', () => _captionFocus.requestFocus()),
                    _storyTool(Icons.emoji_emotions_outlined, 'Stickers', _openStickerPicker),
                    _storyTool(_drawMode ? Icons.done_rounded : Icons.draw_rounded, _drawMode ? 'Done' : 'Draw',
                      () => setState(() => _drawMode = !_drawMode), active: _drawMode),
                    _storyTool(Icons.palette_outlined, 'Filter', _cycleStoryTint),
                    if (!_current.isVideo)
                      _storyTool(Icons.crop_rounded, 'Crop', _cropCurrent),
                    _storyTool(Icons.undo_rounded, 'Undo', _undoStroke,
                      enabled: !_busy && (_strokeUndo[_index]?.isNotEmpty ?? false)),
                    _storyTool(Icons.redo_rounded, 'Redo', _redoStroke,
                      enabled: !_busy && (_strokeRedo[_index]?.isNotEmpty ?? false)),
                  ]),
                ),
                if (_drawMode) ...[
                  const SizedBox(height: 10),
                  Row(children: [
                    const Text('Brush', style: TextStyle(color: Colors.white60, fontSize: 11)),
                    Expanded(
                      child: Slider(
                        value: _brushWidth,
                        min: .004,
                        max: .03,
                        onChanged: _busy ? null : (value) => setState(() => _brushWidth = value),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Clear drawing',
                      onPressed: _busy || (_strokes[_index]?.isEmpty ?? true)
                          ? null
                          : () => setState(() {
                              _strokeUndo.putIfAbsent(_index, () => <List<_GCStoryStroke>>[])
                                  .add(List.of(_strokes[_index] ?? const []));
                              _strokeRedo[_index]?.clear();
                              _strokes.remove(_index);
                            }),
                      icon: const Icon(Icons.delete_outline_rounded, size: 19),
                    ),
                  ]),
                  Wrap(
                    spacing: 12,
                    children: [
                      for (final color in const [0xFFFFFFFF,0xFFFFB3D1,0xFFD8B4FE,0xFFB8F4E3,0xFFFFD166,0xFF111111])
                        GestureDetector(
                          onTap: _busy ? null : () => setState(() => _brushColor = color),
                          child: Container(
                            width: 24, height: 24,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle, color: Color(color),
                              border: Border.all(color: _brushColor == color ? _storyLilac : Colors.white38,
                                width: _brushColor == color ? 3 : 1),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                if (_caption.text.trim().isNotEmpty || _captionFocus.hasFocus) ...[
                  const SizedBox(height: 8),
                  Row(children: [
                    const Text('Text size', style: TextStyle(color: Colors.white60, fontSize: 11)),
                    Expanded(
                      child: Slider(
                        value: _textSize,
                        min: 14,
                        max: 38,
                        onChanged: _busy ? null : (value) => setState(() => _textSize = value),
                      ),
                    ),
                    IconButton(
                      tooltip: _textBold ? 'Use regular text' : 'Use bold text',
                      onPressed: _busy ? null : () => setState(() => _textBold = !_textBold),
                      icon: Icon(Icons.format_bold_rounded,
                        color: _textBold ? _storyLilac : Colors.white54),
                    ),
                    IconButton(
                      tooltip: _textBackgroundEnabled ? 'Remove text background' : 'Add text background',
                      onPressed: _busy ? null : () => setState(() => _textBackgroundEnabled = !_textBackgroundEnabled),
                      icon: Icon(Icons.format_color_fill_rounded,
                        color: _textBackgroundEnabled ? _storyLilac : Colors.white54),
                    ),
                  ]),
                ],
                Row(children: [
                  Expanded(
                    child: TextField(
                      key: ValueKey('story-caption-$_index'),
                      controller: _caption,
                      focusNode: _captionFocus,
                      enabled: !_busy,
                      maxLength: 300,
                      maxLines: 2,
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(fontSize: 14),
                      decoration: InputDecoration(
                        hintText: 'Add text to your Story…',
                        counterText: '',
                        filled: true,
                        fillColor: _storySurface,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Text colour',
                    onPressed: _busy ? null : () {
                      const colors = [0xFFFFFFFF,0xFFFFB3D1,0xFFD8B4FE,0xFFB8F4E3,0xFFFFD166];
                      final colorIndex = colors.indexOf(_textColor);
                      setState(() => _textColor = colors[(colorIndex + 1) % colors.length]);
                    },
                    icon: Icon(Icons.format_color_text_rounded, color: Color(_textColor)),
                  ),
                ]),
                if (widget.media.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(children: [
                      Text('Media ${_index + 1}/${widget.media.length}',
                        style: const TextStyle(color: Colors.white54, fontSize: 11)),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: _busy ? null : () => setState(() => _index = (_index + 1) % widget.media.length),
                        icon: const Icon(Icons.navigate_next_rounded),
                        label: const Text('Next'),
                      ),
                    ]),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(_error!, style: const TextStyle(color: Color(0xFFFF8A9A), fontSize: 12)),
                  ),
                const SizedBox(height: 4),
                const Text(
                  'Drag text and stickers on the canvas. Draw supports brush size, colour, undo and redo.',
                  style: TextStyle(color: Colors.white38, fontSize: 10.5),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _storyTool(IconData icon, String label, VoidCallback onPressed, {
    bool active = false,
    bool enabled = true,
  }) => Padding(
    padding: const EdgeInsets.only(right: 7),
    child: ActionChip(
      avatar: Icon(icon, size: 17, color: active ? _storyBackground : _storyLilac),
      label: Text(label),
      onPressed: _busy || !enabled ? null : onPressed,
      backgroundColor: active ? _storyLilac : _storySurface,
      labelStyle: TextStyle(
        color: active ? _storyBackground : Colors.white,
        fontWeight: FontWeight.w700,
        fontSize: 11,
      ),
      side: BorderSide(color: active ? _storyLilac : Colors.white12),
    ),
  );
}

class _StoryDraftPreview extends StatefulWidget {
  final GCMediaSelection media;
  final Uint8List? croppedImage;
  const _StoryDraftPreview({super.key, required this.media, this.croppedImage});

  @override
  State<_StoryDraftPreview> createState() => _StoryDraftPreviewState();
}

class _StoryDraftPreviewState extends State<_StoryDraftPreview> {
  VideoPlayerController? _controller;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (widget.media.isVideo) _initVideo();
  }

  Future<void> _initVideo() async {
    try {
      final controller = VideoPlayerController.file(widget.media.file);
      _controller = controller;
      await controller.initialize();
      await controller.setLooping(true);
      await controller.setVolume(0);
      if (!mounted) return;
      setState(() {});
      await controller.play();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.media.isVideo) {
      final cropped = widget.croppedImage;
      return cropped == null
          ? Image.file(widget.media.file, fit: BoxFit.cover)
          : Image.memory(cropped, fit: BoxFit.cover);
    }
    final controller = _controller;
    if (_failed) return const Center(child: Icon(Icons.video_file_outlined, size: 52, color: _storyLilac));
    if (controller == null || !controller.value.isInitialized) {
      return const Center(child: CircularProgressIndicator(color: _storyLilac));
    }
    return Center(
      child: AspectRatio(
        aspectRatio: controller.value.aspectRatio > 0 ? controller.value.aspectRatio : 9 / 16,
        child: VideoPlayer(controller),
      ),
    );
  }
}

class GCStoryViewerPage extends StatefulWidget {
  final List<GCStoryGroup> groups;
  final int initialGroupIndex;
  final int initialStoryIndex;
  final String currentUserId;

  const GCStoryViewerPage({
    super.key,
    required this.groups,
    required this.initialGroupIndex,
    this.initialStoryIndex = 0,
    required this.currentUserId,
  });

  @override
  State<GCStoryViewerPage> createState() => _GCStoryViewerPageState();
}

class _GCStoryViewerPageState extends State<GCStoryViewerPage> {
  late int _groupIndex;
  late int _storyIndex;
  String? _url;
  Map<String, String> _overlayImageUrls = const {};
  VideoPlayerController? _video;
  Timer? _timer;
  bool _loading = true;
  bool _muted = true;
  bool _paused = false;
  bool _moving = false;
  String? _error;
  int _loadToken = 0;

  GCStoryGroup get _group => widget.groups[_groupIndex];
  GCStoryItem get _story => _group.stories[_storyIndex];
  bool get _isMine => _story.userId == widget.currentUserId;

  @override
  void initState() {
    super.initState();
    _groupIndex = widget.initialGroupIndex.clamp(0, widget.groups.length - 1);
    _storyIndex = widget.initialStoryIndex.clamp(0, _group.stories.length - 1);
    unawaited(_loadCurrentStory());
  }

  @override
  void dispose() {
    _loadToken++;
    _timer?.cancel();
    _video?.removeListener(_onVideoTick);
    _video?.dispose();
    super.dispose();
  }

  Future<void> _loadCurrentStory() async {
    final token = ++_loadToken;
    _timer?.cancel();
    _moving = false;
    final oldVideo = _video;
    _video = null;
    oldVideo?.removeListener(_onVideoTick);
    await oldVideo?.dispose();
    if (!mounted || token != _loadToken) return;
    setState(() { _loading = true; _url = null; _overlayImageUrls = const {}; _error = null; _paused = false; });
    try {
      if (!_isMine && _story.expiresAt.isAfter(DateTime.now())) {
        await GCStoryBackend.markViewed(_story.id);
      }
      final url = await GCStoryBackend.createMediaUrl(_story.mediaPath);
      final layerPaths = _story.overlays
          .where((overlay) => overlay['type'] == 'image' && overlay['mediaPath'] is String)
          .map((overlay) => overlay['mediaPath'] as String)
          .toSet();
      final layerEntries = await Future.wait(layerPaths.map((path) async =>
          MapEntry(path, await GCStoryBackend.createMediaUrl(path))));
      final overlayImageUrls = Map<String, String>.fromEntries(layerEntries);
      if (!mounted || token != _loadToken) return;
      if (_story.isVideo) {
        final controller = VideoPlayerController.networkUrl(Uri.parse(url));
        _video = controller;
        await controller.initialize();
        if (!mounted || token != _loadToken) {
          await controller.dispose();
          return;
        }
        await controller.setLooping(false);
        await controller.setVolume(_muted ? 0 : 1);
        controller.addListener(_onVideoTick);
        setState(() { _url = url; _overlayImageUrls = overlayImageUrls; _loading = false; });
        await controller.play();
      } else {
        setState(() { _url = url; _overlayImageUrls = overlayImageUrls; _loading = false; });
        _timer = Timer(const Duration(seconds: 5), _advance);
      }
    } catch (_) {
      if (!mounted || token != _loadToken) return;
      setState(() { _loading = false; _error = 'This story could not be opened.'; });
    }
  }

  void _onVideoTick() {
    final controller = _video;
    if (controller == null || !controller.value.isInitialized || _moving) return;
    if (controller.value.duration > Duration.zero &&
        controller.value.position >= controller.value.duration) {
      _moving = true;
      _advance();
    }
  }

  void _advance() {
    if (!mounted) return;
    if (_storyIndex + 1 < _group.stories.length) {
      setState(() => _storyIndex++);
      unawaited(_loadCurrentStory());
    } else if (_groupIndex + 1 < widget.groups.length) {
      setState(() { _groupIndex++; _storyIndex = 0; });
      unawaited(_loadCurrentStory());
    } else {
      Navigator.of(context).pop();
    }
  }

  void _previous() {
    if (_storyIndex > 0) {
      setState(() => _storyIndex--);
      unawaited(_loadCurrentStory());
    } else if (_groupIndex > 0) {
      setState(() {
        _groupIndex--;
        _storyIndex = widget.groups[_groupIndex].stories.length - 1;
      });
      unawaited(_loadCurrentStory());
    }
  }

  Future<void> _toggleSound() async {
    final video = _video;
    if (video == null) return;
    final next = !_muted;
    await video.setVolume(next ? 0 : 1);
    if (mounted) setState(() => _muted = next);
  }

  Future<void> _reportCurrentStory() async {
    await showGCReportDialog(
      context,
      targetUserId: _story.userId,
      storyId: _story.id,
      title: 'Report story',
    );
  }

  Future<void> _muteStoryAuthor() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await GCSocialBackend.muteUser(_story.userId);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('@${_story.username} has been muted. Their posts and Stories will be hidden from your feeds.')),
      );
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('Could not mute this account: $error')));
    }
  }

  Future<void> _deleteCurrent() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: _storySurface,
        title: const Text('Delete this story?'),
        content: const Text('It will be removed for everyone who can view it.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      await GCStoryBackend.deleteStory(_story);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not delete story: $error')));
    }
  }

  void _pause() {
    if (_paused) return;
    _timer?.cancel();
    _video?.pause();
    setState(() => _paused = true);
  }

  void _resume() {
    if (!_paused) return;
    setState(() => _paused = false);
    final video = _video;
    if (video != null) {
      video.play();
    } else {
      _timer = Timer(const Duration(seconds: 5), _advance);
    }
  }

  @override
  Widget build(BuildContext context) {
    final story = _story;
    final video = _video;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(fit: StackFit.expand, children: [
            if (video != null && video.value.isInitialized)
              Center(
                child: AspectRatio(
                  aspectRatio: video.value.aspectRatio > 0 ? video.value.aspectRatio : 9 / 16,
                  child: VideoPlayer(video),
                ),
              )
            else if (_url != null && !story.isVideo)
              Image.network(_url!, fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const Center(child: Icon(Icons.broken_image_outlined, color: Colors.white54, size: 48)))
            else
              const ColoredBox(color: Color(0xFF171625)),
            if (story.overlays.isNotEmpty)
              Positioned.fill(child: IgnorePointer(child: _buildOverlays(story))),
            // Keep tap/hold navigation in the story canvas only. Header actions
            // are separate siblings above this region, so sound/delete/close do
            // not also advance the story.
            Positioned.fill(
              top: 78,
              bottom: 62,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTapUp: (details) {
                  final width = MediaQuery.sizeOf(context).width;
                  if (details.localPosition.dx < width * .34) {
                    _previous();
                  } else {
                    _advance();
                  }
                },
                onLongPressStart: (_) => _pause(),
                onLongPressEnd: (_) => _resume(),
                onVerticalDragEnd: (details) {
                  if ((details.primaryVelocity ?? 0) > 500) Navigator.of(context).pop();
                },
              ),
            ),
            if (story.caption.isNotEmpty && story.overlays.every((item) => item['type'] != 'text'))
              Positioned(
                left: 18, right: 18, bottom: 74,
                child: Text(story.caption, textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700,
                    shadows: [Shadow(color: Colors.black87, blurRadius: 8)])),
              ),
            if (_loading)
              const Center(child: CircularProgressIndicator(color: _storyLilac)),
            if (_error != null)
              Center(child: Text(_error!, style: const TextStyle(color: Colors.white70))),
            Positioned(
              top: 8, left: 10, right: 10,
              child: Column(children: [
                Row(children: [
                  for (var i = 0; i < _group.stories.length; i++)
                    Expanded(
                      child: Container(
                        height: 2.5,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                          color: i <= _storyIndex ? Colors.white : Colors.white38,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                ]),
                const SizedBox(height: 12),
                Row(children: [
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: const Color(0xFF29223B),
                    backgroundImage: _group.avatarUrl == null ? null : NetworkImage(_group.avatarUrl!),
                    child: _group.avatarUrl == null ? const Icon(Icons.person_outline, size: 18, color: _storyLilac) : null,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_group.title ?? _group.username,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Colors.white)),
                      Text(_group.title == null
                          ? _timeLabel(story.createdAt)
                          : '@${_group.username} · ${_timeLabel(story.createdAt)}',
                        style: const TextStyle(fontSize: 10, color: Colors.white70)),
                    ]),
                  ),
                  if (story.isVideo)
                    IconButton(
                      tooltip: _muted ? 'Turn sound on' : 'Mute story',
                      onPressed: _toggleSound,
                      icon: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, color: Colors.white),
                    ),
                  PopupMenuButton<String>(
                    tooltip: 'Story options',
                    icon: const Icon(Icons.more_horiz_rounded, color: Colors.white),
                    onSelected: (value) {
                      if (value == 'delete') _deleteCurrent();
                      if (value == 'report') _reportCurrentStory();
                      if (value == 'mute') _muteStoryAuthor();
                    },
                    itemBuilder: (_) => _isMine
                        ? const [
                            PopupMenuItem<String>(
                              value: 'delete',
                              child: Row(children: [
                                Icon(Icons.delete_outline_rounded, color: Color(0xFFFF8A9A), size: 19),
                                SizedBox(width: 10),
                                Text('Delete story'),
                              ]),
                            ),
                          ]
                        : const [
                            PopupMenuItem<String>(
                              value: 'report',
                              child: Row(children: [
                                Icon(Icons.flag_outlined, color: Color(0xFFFFC46B), size: 19),
                                SizedBox(width: 10),
                                Text('Report story'),
                              ]),
                            ),
                            PopupMenuItem<String>(
                              value: 'mute',
                              child: Row(children: [
                                Icon(Icons.volume_off_outlined, size: 19),
                                SizedBox(width: 10),
                                Text('Mute account'),
                              ]),
                            ),
                          ],
                  ),
                  IconButton(tooltip: 'Close story', onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, color: Colors.white)),
                ]),
              ]),
            ),
            if (_isMine)
              Positioned(
                left: 18, bottom: 12,
                child: Row(children: [
                  const Icon(Icons.visibility_outlined, color: Colors.white, size: 18),
                  const SizedBox(width: 7),
                  Text('${story.viewCount}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                  const SizedBox(width: 5),
                  const Text('views', style: TextStyle(color: Colors.white70, fontSize: 11)),
                ]),
              ),
            if (_paused)
              const Center(child: Icon(Icons.pause_circle_filled_rounded, color: Colors.white70, size: 56)),
          ]),
      ),
    );
  }

  Widget _buildOverlays(GCStoryItem story) {
    final strokes = story.overlays
        .where((overlay) => overlay['type'] == 'stroke')
        .map(_GCStoryStroke.fromOverlay)
        .toList(growable: false);
    return LayoutBuilder(
      builder: (context, constraints) => Stack(children: [
        for (final overlay in story.overlays)
          if (overlay['type'] == 'tint')
            Positioned.fill(
              child: ColoredBox(
                color: Color((overlay['color'] as num?)?.toInt() ?? 0x00000000),
              ),
            ),
        if (strokes.isNotEmpty)
          Positioned.fill(
            child: CustomPaint(painter: _GCStoryStrokePainter(strokes)),
          ),
        for (final overlay in story.overlays)
          if (overlay['type'] == 'image')
            Builder(builder: (context) {
              final path = overlay['mediaPath'] as String?;
              final imageUrl = path == null ? null : _overlayImageUrls[path];
              if (imageUrl == null) return const SizedBox.shrink();
              final widthFactor = ((overlay['width'] as num?)?.toDouble() ?? .48)
                  .clamp(.08, .92).toDouble();
              final scale = ((overlay['scale'] as num?)?.toDouble() ?? 1)
                  .clamp(.15, 3.2).toDouble();
              final aspectRatio = ((overlay['aspectRatio'] as num?)?.toDouble() ?? 1)
                  .clamp(.15, 5.0).toDouble();
              final width = constraints.maxWidth * widthFactor * scale;
              return Positioned(
                left: (constraints.maxWidth * ((overlay['x'] as num?)?.toDouble() ?? .5))
                    .clamp(0.0, constraints.maxWidth).toDouble(),
                top: (constraints.maxHeight * ((overlay['y'] as num?)?.toDouble() ?? .5))
                    .clamp(0.0, constraints.maxHeight).toDouble(),
                child: FractionalTranslation(
                  translation: const Offset(-.5, -.5),
                  child: Transform.rotate(
                    angle: (overlay['rotation'] as num?)?.toDouble() ?? 0,
                    child: Image.network(
                      imageUrl,
                      width: width,
                      height: width / aspectRatio,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              );
            }),
        for (final overlay in story.overlays)
          if (overlay['type'] == 'text' || overlay['type'] == 'emoji')
            Positioned(
              left: (constraints.maxWidth * ((overlay['x'] as num?)?.toDouble() ?? .5)).clamp(0.0, constraints.maxWidth - 20).toDouble(),
              top: (constraints.maxHeight * ((overlay['y'] as num?)?.toDouble() ?? .7)).clamp(0.0, constraints.maxHeight - 40).toDouble(),
              child: FractionalTranslation(
                translation: const Offset(-0.5, -0.5),
                child: Transform.rotate(
                  angle: (overlay['rotation'] as num?)?.toDouble() ?? 0,
                  child: Transform.scale(
                    scale: ((overlay['scale'] as num?)?.toDouble() ?? 1).clamp(.18, 3.4).toDouble(),
                    child: overlay['type'] == 'emoji'
                        ? Text(
                            overlay['text'] as String? ?? '✨',
                            style: TextStyle(
                              fontSize: ((overlay['fontSize'] as num?)?.toDouble() ?? 54).clamp(14.0, 110.0).toDouble(),
                            ),
                          )
                        : Container(
                            constraints: BoxConstraints(
                              maxWidth: constraints.maxWidth *
                                  ((overlay['width'] as num?)?.toDouble() ?? .78).clamp(.1, .95).toDouble(),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              color: Color((overlay['backgroundColor'] as num?)?.toInt() ?? 0x66000000),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              overlay['text'] as String? ?? '',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Color((overlay['color'] as num?)?.toInt() ?? 0xFFFFFFFF),
                                fontSize: ((overlay['fontSize'] as num?)?.toDouble() ?? 19).clamp(12.0, 66.0).toDouble(),
                                fontWeight: overlay['bold'] == false ? FontWeight.w500 : FontWeight.w800,
                                shadows: const [Shadow(color: Colors.black87, blurRadius: 7)],
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ),
      ]),
    );
  }

  String _timeLabel(DateTime time) {
    final minutes = DateTime.now().difference(time).inMinutes;
    if (minutes < 1) return 'now';
    if (minutes < 60) return '${minutes}m';
    final hours = minutes ~/ 60;
    if (hours < 24) return '${hours}h';
    return '1d';
  }
}
