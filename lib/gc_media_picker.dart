import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

enum GCMediaPickerKind { all, images, videos }

/// A selected library item. The original device file is passed to the caller;
/// upload screens remain responsible for validating file size and format.
class GCMediaSelection {
  final AssetEntity asset;
  final File file;

  const GCMediaSelection({required this.asset, required this.file});

  bool get isVideo => asset.type == AssetType.video;

  String get extension {
    final name = file.path.split(Platform.pathSeparator).last;
    final dot = name.lastIndexOf('.');
    return dot < 0 ? (isVideo ? 'mp4' : 'jpg') : name.substring(dot + 1).toLowerCase();
  }

  String get mimeType {
    final ext = extension;
    const imageTypes = {
      'jpg': 'image/jpeg',
      'jpeg': 'image/jpeg',
      'png': 'image/png',
      'webp': 'image/webp',
      'gif': 'image/gif',
      'heic': 'image/heic',
      'heif': 'image/heif',
    };
    const videoTypes = {
      'mp4': 'video/mp4',
      'mov': 'video/quicktime',
      'webm': 'video/webm',
      'm4v': 'video/x-m4v',
    };
    return (isVideo ? videoTypes[ext] : imageTypes[ext]) ?? 'application/octet-stream';
  }
}

/// GC's own gallery surface shared by posts, reels, profile images, stories and
/// chat attachments. Uses Android/iOS media-library APIs, not the system UI.
class GCMediaPickerPage extends StatefulWidget {
  final GCMediaPickerKind kind;
  final int maxSelection;
  final String title;

  const GCMediaPickerPage({
    super.key,
    this.kind = GCMediaPickerKind.all,
    this.maxSelection = 1,
    this.title = 'Gallery',
  }) : assert(maxSelection > 0);

  @override
  State<GCMediaPickerPage> createState() => _GCMediaPickerPageState();
}

class _GCMediaPickerPageState extends State<GCMediaPickerPage> {
  final ScrollController _scrollController = ScrollController();
  List<AssetPathEntity> _albums = const [];
  List<AssetEntity> _assets = const [];
  AssetPathEntity? _album;
  final List<AssetEntity> _selected = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  bool _permissionDenied = false;
  String? _error;
  int _page = 0;
  static const int _pageSize = 60;

  RequestType get _requestType => switch (widget.kind) {
    GCMediaPickerKind.images => RequestType.image,
    GCMediaPickerKind.videos => RequestType.video,
    GCMediaPickerKind.all => RequestType.common,
  };

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadAlbums();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _loading || _loadingMore || !_hasMore) return;
    if (_scrollController.position.extentAfter < 500) _loadMore();
  }

  Future<void> _loadAlbums() async {
    setState(() { _loading = true; _error = null; _permissionDenied = false; });
    try {
      final permission = await PhotoManager.requestPermissionExtend();
      if (!permission.isAuth && !permission.hasAccess) {
        if (!mounted) return;
        setState(() { _loading = false; _permissionDenied = true; });
        return;
      }
      final albums = await PhotoManager.getAssetPathList(
        type: _requestType,
        hasAll: true,
        onlyAll: false,
      );
      if (!mounted) return;
      if (albums.isEmpty) {
        setState(() { _albums = const []; _assets = const []; _loading = false; _hasMore = false; });
        return;
      }
      setState(() { _albums = albums; _album = albums.first; });
      await _loadFirstPage();
    } catch (error) {
      if (mounted) setState(() { _loading = false; _error = 'GC could not read your gallery. $error'; });
    }
  }

  Future<void> _loadFirstPage() async {
    final album = _album;
    if (album == null) return;
    setState(() { _loading = true; _loadingMore = false; _page = 0; _hasMore = true; _assets = const []; _error = null; });
    try {
      final rows = await album.getAssetListPaged(page: 0, size: _pageSize);
      if (!mounted) return;
      setState(() { _assets = rows; _page = 1; _hasMore = rows.length == _pageSize; _loading = false; });
    } catch (error) {
      if (mounted) setState(() { _loading = false; _error = 'Could not load this album. $error'; });
    }
  }

  Future<void> _loadMore() async {
    final album = _album;
    if (album == null || !_hasMore || _loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final rows = await album.getAssetListPaged(page: _page, size: _pageSize);
      if (!mounted) return;
      setState(() {
        _assets = [..._assets, ...rows];
        _page++;
        _hasMore = rows.length == _pageSize;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _changeKind(GCMediaPickerKind kind) async {
    if (kind == widget.kind) return;
    // The picker route's kind is fixed by its caller. Avoid changing the
    // meaning of the result while a caller expects only images or only video.
  }

  void _toggle(AssetEntity asset) {
    setState(() {
      if (_selected.any((item) => item.id == asset.id)) {
        _selected.removeWhere((item) => item.id == asset.id);
      } else if (_selected.length < widget.maxSelection) {
        _selected.add(asset);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Choose up to ${widget.maxSelection} items.')),
        );
      }
    });
  }

  Future<void> _finish() async {
    if (_selected.isEmpty) return;
    final result = <GCMediaSelection>[];
    for (final asset in _selected) {
      final file = await asset.file;
      if (file != null && await file.exists()) {
        result.add(GCMediaSelection(asset: asset, file: file));
      }
    }
    if (!mounted) return;
    if (result.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Those files are no longer available. Choose them again.')),
      );
      return;
    }
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final dark = const Color(0xFF090912);
    final accent = const Color(0xFFD8B4FE);
    return Scaffold(
      backgroundColor: dark,
      appBar: AppBar(
        backgroundColor: dark,
        title: Text(widget.title),
        actions: [
          if (_selected.isNotEmpty)
            TextButton(onPressed: () => setState(_selected.clear), child: const Text('Clear')),
        ],
      ),
      body: _permissionDenied
          ? _permissionPanel()
          : _error != null
              ? _messagePanel(_error!, action: TextButton(onPressed: _loadAlbums, child: const Text('Try again')))
              : _loading && _assets.isEmpty
                  ? const Center(child: CircularProgressIndicator(color: Color(0xFFD8B4FE)))
                  : _albums.isEmpty
                      ? _messagePanel('No photos or videos were found on this device.')
                      : Column(children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                            child: Row(children: [
                              Expanded(
                                child: DropdownButtonHideUnderline(
                                  child: DropdownButton<AssetPathEntity>(
                                    value: _album,
                                    isExpanded: true,
                                    dropdownColor: const Color(0xFF171625),
                                    icon: const Icon(Icons.keyboard_arrow_down_rounded, color: accent),
                                    items: _albums.map((album) => DropdownMenuItem(
                                      value: album,
                                      child: Text(album.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                    )).toList(),
                                    onChanged: (album) {
                                      if (album == null || album == _album) return;
                                      setState(() { _album = album; _selected.clear(); });
                                      _loadFirstPage();
                                    },
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                widget.kind == GCMediaPickerKind.images ? 'PHOTOS'
                                    : widget.kind == GCMediaPickerKind.videos ? 'VIDEOS' : 'PHOTOS + VIDEOS',
                                style: const TextStyle(color: Colors.white54, fontSize: 10, letterSpacing: 1, fontWeight: FontWeight.w700),
                              ),
                            ]),
                          ),
                          Expanded(
                            child: _assets.isEmpty
                                ? _messagePanel('This album is empty.')
                                : GridView.builder(
                                    controller: _scrollController,
                                    padding: const EdgeInsets.fromLTRB(3, 0, 3, 12),
                                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 3,
                                      crossAxisSpacing: 3,
                                      mainAxisSpacing: 3,
                                    ),
                                    itemCount: _assets.length + (_loadingMore ? 3 : 0),
                                    itemBuilder: (context, index) {
                                      if (index >= _assets.length) {
                                        return const ColoredBox(color: Color(0xFF171625));
                                      }
                                      final asset = _assets[index];
                                      final selectedIndex = _selected.indexWhere((item) => item.id == asset.id);
                                      return _GCMediaTile(
                                        key: ValueKey(asset.id),
                                        asset: asset,
                                        selectedIndex: selectedIndex,
                                        onTap: () => _toggle(asset),
                                      );
                                    },
                                  ),
                          ),
                          SafeArea(
                            top: false,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                              child: SizedBox(
                                width: double.infinity,
                                height: 50,
                                child: FilledButton(
                                  onPressed: _selected.isEmpty ? null : _finish,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: accent,
                                    foregroundColor: dark,
                                    disabledBackgroundColor: const Color(0xFF29243A),
                                  ),
                                  child: Text(_selected.isEmpty
                                      ? 'Select media'
                                      : 'Next · ${_selected.length}${widget.maxSelection == 1 ? '' : ' selected'}'),
                                ),
                              ),
                            ),
                          ),
                        ]),
    );
  }

  Widget _permissionPanel() => _messagePanel(
    'GC needs access to the photos or videos you choose. Your selection stays on this device until you share it.',
    action: Column(children: [
      FilledButton(
        onPressed: _loadAlbums,
        child: const Text('Allow gallery access'),
      ),
      TextButton(onPressed: PhotoManager.openSetting, child: const Text('Open device settings')),
    ]),
  );

  Widget _messagePanel(String message, {Widget? action}) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.photo_library_outlined, size: 44, color: Color(0xFFD8B4FE)),
        const SizedBox(height: 14),
        Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, height: 1.45)),
        if (action != null) ...[const SizedBox(height: 16), action],
      ]),
    ),
  );
}

class _GCMediaTile extends StatefulWidget {
  final AssetEntity asset;
  final int selectedIndex;
  final VoidCallback onTap;
  const _GCMediaTile({super.key, required this.asset, required this.selectedIndex, required this.onTap});

  @override
  State<_GCMediaTile> createState() => _GCMediaTileState();
}

class _GCMediaTileState extends State<_GCMediaTile> {
  late Future<Uint8List?> _thumbnail;

  @override
  void initState() {
    super.initState();
    _thumbnail = widget.asset.thumbnailDataWithSize(const ThumbnailSize(240, 240));
  }

  @override
  void didUpdateWidget(covariant _GCMediaTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset.id != widget.asset.id) {
      _thumbnail = widget.asset.thumbnailDataWithSize(const ThumbnailSize(240, 240));
    }
  }

  String _durationLabel(int seconds) {
    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;
    return '$minutes:${remainder.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selectedIndex >= 0;
    return GestureDetector(
      onTap: widget.onTap,
      child: Stack(fit: StackFit.expand, children: [
        FutureBuilder<Uint8List?>(
          future: _thumbnail,
          builder: (context, snapshot) => snapshot.hasData
              ? Image.memory(snapshot.data!, fit: BoxFit.cover, gaplessPlayback: true)
              : const ColoredBox(color: Color(0xFF211B35)),
        ),
        if (widget.asset.type == AssetType.video)
          Positioned(
            left: 5,
            bottom: 5,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 14),
              Text(_durationLabel(widget.asset.duration), style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
            ]),
          ),
        if (selected)
          const ColoredBox(color: Color(0x552B1554)),
        Positioned(
          top: 6,
          right: 6,
          child: Container(
            width: 23,
            height: 23,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? const Color(0xFF8B5CF6) : Colors.black45,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 1.2),
            ),
            child: selected
                ? Text('${widget.selectedIndex + 1}', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800))
                : null,
          ),
        ),
      ]),
    );
  }
}
