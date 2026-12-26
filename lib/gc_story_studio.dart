import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'gc_image_editor.dart';
import 'gc_media_picker.dart';
import 'gc_story_backend.dart';

const _studioBg = Color(0xFF050507);
const _studioPanel = Color(0xFF17171D);
const _studioAccent = Color(0xFFD8B4FE);

class GCStoryStudioPage extends StatefulWidget {
  final List<GCMediaSelection> media;

  const GCStoryStudioPage({super.key, required this.media});

  @override
  State<GCStoryStudioPage> createState() => _GCStoryStudioPageState();
}

class _GCStoryStudioPageState extends State<GCStoryStudioPage> {
  late final List<_StoryDraft> _drafts;
  late final bool _photoCollageMode;
  late final TextEditingController _textController;
  String? _editingTextLayerId;
  bool _textEditorOpen = false;
  bool _initialLayersLoading = false;
  int _pageIndex = 0;
  String? _selectedLayerId;
  bool _drawMode = false;
  bool _publishing = false;
  int _publishedCount = 0;
  String? _error;
  int _brushColor = 0xFFFFFFFF;
  double _brushWidth = .009;
  double _gestureStartScale = 1;
  double _gestureStartRotation = 0;
  Offset _gestureStartCenter = Offset.zero;
  Offset _gestureDelta = Offset.zero;
  List<List<_StoryStroke>> _strokeUndo = [];
  List<List<_StoryStroke>> _strokeRedo = [];

  _StoryDraft get _draft => _drafts[_pageIndex];
  _StoryLayer? get _selectedLayer {
    final id = _selectedLayerId;
    if (id == null) return null;
    for (final layer in _draft.layers) {
      if (layer.id == id) return layer;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController();
    _photoCollageMode = widget.media.isNotEmpty && widget.media.every((item) => !item.isVideo);
    _drafts = List.generate(_photoCollageMode ? 1 : widget.media.length, (_) => _StoryDraft());
    if (_photoCollageMode) {
      _drafts.first.useGradientBackground = true;
      _initialLayersLoading = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadInitialPhotoLayers());
    }
  }

  Future<void> _loadInitialPhotoLayers() async {
    final draft = _drafts.first;
    for (var index = 0; index < widget.media.length && index < 8; index++) {
      final item = widget.media[index];
      try {
        final bytes = await item.file.readAsBytes();
        if (!mounted) return;
        if (bytes.isEmpty || bytes.length > 10 * 1024 * 1024) continue;
        final ratio = item.asset.width > 0 && item.asset.height > 0
            ? item.asset.width / item.asset.height
            : 1.0;
        final layer = _StoryLayer(
          id: 'source-$index',
          type: 'image',
          imageBytes: bytes,
          extension: item.extension,
          mimeType: item.mimeType,
          aspectRatio: ratio.clamp(.15, 5.0).toDouble(),
          x: index == 0 ? .5 : .5 + (index.isEven ? -.08 : .08),
          y: index == 0 ? .5 : .5 + (index.isEven ? .07 : -.07),
          width: index == 0 ? .72 : .43,
          rotation: index == 0 ? 0 : (index.isEven ? -.06 : .06),
        );
        draft.layers.add(layer);
        if (mounted) setState(() => _selectedLayerId = layer.id);
      } catch (_) {
        _message('One selected photo could not be loaded.');
      }
    }
    if (mounted) setState(() => _initialLayersLoading = false);
  }

  Future<Uint8List> _buildGradientBackground() async {
    const width = 720;
    const height = 1280;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()));
    final bounds = Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
    final paint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF24164A), Color(0xFF65418A), Color(0xFFB36B91), Color(0xFF202A50)],
        stops: [0, .36, .72, 1],
      ).createShader(bounds);
    canvas.drawRect(bounds, paint);
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    if (data == null) throw StateError('Could not create the Story background.');
    return data.buffer.asUint8List();
  }

  void _selectLayer(String? id) {
    if (_selectedLayerId == id) return;
    setState(() {
      _selectedLayerId = id;
      _drawMode = false;
    });
  }

  void _addLayer(_StoryLayer layer) {
    if (_draft.layers.length >= 11) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('A Story can contain up to 11 editable layers.')),
      );
      return;
    }
    setState(() {
      _draft.layers.add(layer);
      _selectedLayerId = layer.id;
      _drawMode = false;
      _error = null;
    });
  }

  Future<void> _addPhotos() async {
    if (_publishing) return;
    final remaining = 8 - _draft.layers.where((layer) => layer.type == 'image').length;
    if (remaining <= 0) {
      _message('You can add up to eight photo layers to one Story.');
      return;
    }
    final selected = await Navigator.of(context).push<List<GCMediaSelection>>(
      MaterialPageRoute(
        builder: (_) => GCMediaPickerPage(
          kind: GCMediaPickerKind.images,
          maxSelection: remaining,
          title: 'Add photo layers',
        ),
      ),
    );
    if (selected == null || !mounted) return;
    var added = 0;
    for (final item in selected) {
      if (item.isVideo) continue;
      final mime = item.mimeType;
      if (!const {'image/jpeg', 'image/png', 'image/webp'}.contains(mime)) {
        _message('Use JPG, PNG or WebP for photo layers.');
        continue;
      }
      try {
        final bytes = await item.file.readAsBytes();
        if (!mounted) return;
        if (bytes.isEmpty || bytes.length > 10 * 1024 * 1024) {
          _message('Each added photo must be 10 MB or smaller.');
          continue;
        }
        final width = item.asset.width;
        final height = item.asset.height;
        final ratio = width > 0 && height > 0 ? width / height : 1.0;
        final layer = _StoryLayer(
          id: _newId(),
          type: 'image',
          imageBytes: bytes,
          extension: item.extension,
          mimeType: mime,
          aspectRatio: ratio.clamp(.15, 5.0).toDouble(),
          x: .50 + (added.isEven ? -.035 : .035),
          y: .48 + (added.isEven ? .025 : -.025),
          width: .52,
        );
        _addLayer(layer);
        added++;
      } catch (_) {
        _message('GC could not open one of those photos.');
      }
    }
  }

  void _addText() {
    _editingTextLayerId = null;
    _textController.clear();
    setState(() => _textEditorOpen = true);
  }

  void _saveTextLayer() {
    final value = _textController.text.trim();
    final editingId = _editingTextLayerId;
    if (value.isEmpty) {
      setState(() => _textEditorOpen = false);
      return;
    }
    if (editingId != null) {
      final index = _draft.layers.indexWhere((layer) => layer.id == editingId);
      if (index >= 0) {
        setState(() {
          _draft.layers[index] = _draft.layers[index].copyWith(text: value);
          _selectedLayerId = editingId;
          _textEditorOpen = false;
        });
        return;
      }
    }
    _addLayer(_StoryLayer(
      id: _newId(),
      type: 'text',
      text: value,
      x: .50,
      y: .54,
      width: .78,
      fontSize: 29,
      color: 0xFFFFFFFF,
      backgroundColor: 0x66000000,
      bold: true,
    ));
    setState(() => _textEditorOpen = false);
  }

  Future<void> _openStickers() async {
    const stickers = [
      '✨','💜','🌙','🫶','🎉','🌸','❤️','🦋','⭐','☁️','🌷','🍓',
      '🧸','🎧','🪩','💫','🥹','😂','😍','🔥','🪻','🌈','☀️','🖤',
      '🤍','💗','💌','🌻','🍒','🪐','🧿','🐈','🐾','🎀','🥳','😎',
    ];
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: _studioPanel,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 26),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              const Expanded(child: Text('Stickers', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18))),
              IconButton(onPressed: () => Navigator.pop(sheetContext), icon: const Icon(Icons.close_rounded)),
            ]),
            const SizedBox(height: 10),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: stickers.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 6,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemBuilder: (context, index) => InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () {
                  _addLayer(_StoryLayer(
                    id: _newId(),
                    type: 'emoji',
                    text: stickers[index],
                    x: .50,
                    y: .46,
                    width: .35,
                    fontSize: 54,
                  ));
                  Navigator.pop(sheetContext);
                },
                child: Center(child: Text(stickers[index], style: const TextStyle(fontSize: 29))),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _cropBackground() async {
    final media = widget.media[_photoCollageMode ? 0 : _pageIndex];
    if (_publishing || media.isVideo) return;
    try {
      final source = _draft.croppedBackground ?? await media.file.readAsBytes();
      if (!mounted) return;
      final result = await Navigator.of(context).push<Uint8List>(
        MaterialPageRoute(
          builder: (_) => GCImageEditorPage(
            bytes: source,
            aspectRatio: 9 / 16,
            title: 'Adjust Story background',
          ),
        ),
      );
      if (result != null && mounted) setState(() => _draft.croppedBackground = result);
    } catch (_) {
      _message('GC could not open the crop editor.');
    }
  }

  void _cycleFilter() {
    const tints = <int>[
      0x00000000,
      0x264A148C,
      0x26AD1457,
      0x263F51B5,
      0x2626A69A,
      0x26F9A825,
      0x26000000,
    ];
    final index = tints.indexOf(_draft.tint);
    setState(() => _draft.tint = tints[(index + 1) % tints.length]);
  }

  void _startLayerGesture(String id) {
    final index = _draft.layers.indexWhere((item) => item.id == id);
    if (index < 0) return;
    final layer = _draft.layers[index];
    _gestureStartScale = layer.scale;
    _gestureStartRotation = layer.rotation;
    _gestureStartCenter = Offset(layer.x, layer.y);
    _gestureDelta = Offset.zero;
    if (_selectedLayerId != id) setState(() => _selectedLayerId = id);
  }

  void _updateLayerGesture(String id, ScaleUpdateDetails details, Size canvas) {
    final index = _draft.layers.indexWhere((item) => item.id == id);
    if (index < 0) return;
    _gestureDelta += details.focalPointDelta;
    final current = _draft.layers[index];
    final nextCenter = Offset(
      (_gestureStartCenter.dx + _gestureDelta.dx / canvas.width).clamp(-.1, 1.1).toDouble(),
      (_gestureStartCenter.dy + _gestureDelta.dy / canvas.height).clamp(-.1, 1.1).toDouble(),
    );
    _draft.layers[index] = current.copyWith(
      x: nextCenter.dx,
      y: nextCenter.dy,
      scale: (_gestureStartScale * details.scale).clamp(.18, 3.4).toDouble(),
      rotation: _gestureStartRotation + details.rotation,
    );
    setState(() {});
  }

  void _editTextLayer(String id) {
    final index = _draft.layers.indexWhere((layer) => layer.id == id);
    if (index < 0 || _draft.layers[index].type != 'text') return;
    _editingTextLayerId = id;
    _textController.text = _draft.layers[index].text;
    setState(() => _textEditorOpen = true);
  }

  Future<void> _cropSelectedPhoto(String id) async {
    final index = _draft.layers.indexWhere((layer) => layer.id == id);
    if (index < 0) return;
    final layer = _draft.layers[index];
    final bytes = layer.imageBytes;
    if (layer.type != 'image' || bytes == null) return;
    try {
      final result = await Navigator.of(context).push<Uint8List>(
        MaterialPageRoute(
          builder: (_) => GCImageEditorPage(
            bytes: bytes,
            aspectRatio: layer.aspectRatio,
            title: 'Crop photo layer',
          ),
        ),
      );
      if (!mounted || result == null) return;
      final currentIndex = _draft.layers.indexWhere((item) => item.id == id);
      if (currentIndex < 0) return;
      setState(() => _draft.layers[currentIndex] =
          _draft.layers[currentIndex].copyWith(imageBytes: result));
    } catch (_) {
      _message('GC could not crop this photo layer.');
    }
  }

  void _deleteSelected() {
    final id = _selectedLayerId;
    if (id == null) return;
    setState(() {
      _draft.layers.removeWhere((layer) => layer.id == id);
      _selectedLayerId = null;
    });
  }

  void _duplicateSelected() {
    final layer = _selectedLayer;
    if (layer == null || _draft.layers.length >= 11) return;
    final copy = layer.copyWith(
      id: _newId(),
      x: (layer.x + .045).clamp(-.1, 1.1).toDouble(),
      y: (layer.y + .045).clamp(-.1, 1.1).toDouble(),
    );
    _addLayer(copy);
  }

  void _moveLayer(bool forward) {
    final id = _selectedLayerId;
    if (id == null) return;
    final index = _draft.layers.indexWhere((layer) => layer.id == id);
    final next = forward ? index + 1 : index - 1;
    if (index < 0 || next < 0 || next >= _draft.layers.length) return;
    setState(() {
      final layer = _draft.layers.removeAt(index);
      _draft.layers.insert(next, layer);
    });
  }

  void _setSelectedTextColor(int color) {
    final id = _selectedLayerId;
    if (id == null) return;
    final index = _draft.layers.indexWhere((layer) => layer.id == id);
    if (index < 0) return;
    setState(() => _draft.layers[index] = _draft.layers[index].copyWith(color: color));
  }

  void _toggleTextBackground() {
    final id = _selectedLayerId;
    if (id == null) return;
    final index = _draft.layers.indexWhere((layer) => layer.id == id);
    if (index < 0) return;
    final layer = _draft.layers[index];
    setState(() => _draft.layers[index] = layer.copyWith(
      backgroundColor: layer.backgroundColor == 0 ? 0x66000000 : 0,
    ));
  }

  void _toggleTextBold() {
    final id = _selectedLayerId;
    if (id == null) return;
    final index = _draft.layers.indexWhere((layer) => layer.id == id);
    if (index < 0) return;
    final layer = _draft.layers[index];
    setState(() => _draft.layers[index] = layer.copyWith(bold: !layer.bold));
  }

  void _changeTextSize(double value) {
    final id = _selectedLayerId;
    if (id == null) return;
    final index = _draft.layers.indexWhere((layer) => layer.id == id);
    if (index < 0) return;
    setState(() => _draft.layers[index] = _draft.layers[index].copyWith(fontSize: value));
  }

  void _startStroke(DragStartDetails details, Size size) {
    if (_draft.strokes.length >= 8) {
      _message('You can add up to eight drawing strokes per Story.');
      return;
    }
    _strokeUndo.add(_draft.strokes.map((stroke) => stroke.copy()).toList());
    _strokeRedo.clear();
    _draft.strokes.add(_StoryStroke(
      color: _brushColor,
      width: _brushWidth,
      points: [_normalizePoint(details.localPosition, size)],
    ));
    setState(() {});
  }

  void _extendStroke(DragUpdateDetails details, Size size) {
    if (_draft.strokes.isEmpty) return;
    final last = _draft.strokes.last;
    _draft.strokes[_draft.strokes.length - 1] = last.copyWith(
      points: [...last.points, _normalizePoint(details.localPosition, size)],
    );
    setState(() {});
  }

  Offset _normalizePoint(Offset point, Size size) => Offset(
    (point.dx / size.width).clamp(0.0, 1.0).toDouble(),
    (point.dy / size.height).clamp(0.0, 1.0).toDouble(),
  );

  void _undoDrawing() {
    if (_strokeUndo.isEmpty) return;
    _strokeRedo.add(_draft.strokes.map((stroke) => stroke.copy()).toList());
    setState(() => _draft.strokes = _strokeUndo.removeLast());
  }

  void _redoDrawing() {
    if (_strokeRedo.isEmpty) return;
    _strokeUndo.add(_draft.strokes.map((stroke) => stroke.copy()).toList());
    setState(() => _draft.strokes = _strokeRedo.removeLast());
  }

  Future<void> _publish() async {
    if (_publishing) return;
    setState(() {
      _publishing = true;
      _publishedCount = 0;
      _error = null;
    });
    final createdStories = <GCStoryItem>[];
    var pendingLayerPaths = <String>[];
    try {
      for (var index = 0; index < _drafts.length; index++) {
        final media = widget.media[index];
        if (media.isVideo && media.asset.duration > 60) {
          throw StateError('Story videos must be 60 seconds or shorter. Trim the video before sharing.');
        }
        final draft = _drafts[index];
        final backgroundBytes = draft.useGradientBackground
            ? await _buildGradientBackground()
            : draft.croppedBackground ?? await media.file.readAsBytes();
        if (backgroundBytes.isEmpty || backgroundBytes.length > 50 * 1024 * 1024) {
          throw StateError('Each Story background must be smaller than 50 MB.');
        }
        final overlays = <Map<String, dynamic>>[];
        for (final layer in draft.layers) {
          if (layer.type == 'image') {
            final bytes = layer.imageBytes;
            if (bytes == null) continue;
            final path = await GCStoryBackend.uploadStoryLayerImage(
              bytes: bytes,
              extension: layer.extension,
              mimeType: layer.mimeType,
            );
            pendingLayerPaths.add(path);
            overlays.add({
              'type': 'image',
              'mediaPath': path,
              'x': layer.x,
              'y': layer.y,
              'width': layer.width,
              'scale': layer.scale,
              'rotation': layer.rotation,
              'aspectRatio': layer.aspectRatio,
            });
          } else {
            overlays.add({
              'type': layer.type,
              'text': layer.text,
              'x': layer.x,
              'y': layer.y,
              'width': layer.width,
              'scale': layer.scale,
              'rotation': layer.rotation,
              'fontSize': layer.fontSize,
              'color': layer.color,
              'backgroundColor': layer.backgroundColor,
              'bold': layer.bold,
            });
          }
        }
        if (draft.tint != 0) overlays.add({'type': 'tint', 'color': draft.tint});
        overlays.addAll(draft.strokes.map((stroke) => stroke.toOverlay()));
        if (overlays.length > 20) {
          throw StateError('This Story has too many layers. Remove a few and try again.');
        }
        final story = await GCStoryBackend.createStory(
          bytes: backgroundBytes,
          extension: draft.useGradientBackground ? 'png' : draft.croppedBackground != null ? 'jpg' : media.extension,
          mimeType: draft.useGradientBackground ? 'image/png' : draft.croppedBackground != null ? 'image/jpeg' : media.mimeType,
          caption: '',
          overlays: overlays,
        );
        createdStories.add(story);
        pendingLayerPaths = [];
        if (mounted) setState(() => _publishedCount = index + 1);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (pendingLayerPaths.isNotEmpty) {
        try {
          await GCStoryBackend.removeStoryLayerImages(pendingLayerPaths);
        } catch (_) {}
      }
      for (final story in createdStories.reversed) {
        try {
          await GCStoryBackend.deleteStory(story);
        } catch (_) {}
      }
      if (mounted) setState(() => _error = 'Could not publish the Story batch. No completed items were kept. $error');
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  String _newId() => '${DateTime.now().microsecondsSinceEpoch}-${_draft.layers.length}';

  Widget _toolButton(IconData icon, String label, VoidCallback onTap, {bool active = false}) {
    return GestureDetector(
      onTap: _publishing ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 43,
            height: 43,
            decoration: BoxDecoration(
              color: active ? _studioAccent : const Color(0xB8000000),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withValues(alpha: .19)),
            ),
            child: Icon(icon, size: 21, color: active ? _studioBg : Colors.white),
          ),
          const SizedBox(height: 3),
          Text(label, style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }

  Widget _buildLayer(_StoryLayer layer, Size canvas) {
    final selected = layer.id == _selectedLayerId;
    Widget child;
    if (layer.type == 'image') {
      final bytes = layer.imageBytes;
      if (bytes == null) return const SizedBox.shrink();
      child = SizedBox(
        width: canvas.width * layer.width,
        height: canvas.width * layer.width / layer.aspectRatio,
        child: Image.memory(bytes, fit: BoxFit.contain, gaplessPlayback: true),
      );
    } else if (layer.type == 'emoji') {
      child = Text(layer.text, style: TextStyle(
        fontSize: layer.fontSize,
        shadows: const [Shadow(color: Colors.black54, blurRadius: 8)],
      ));
    } else {
      child = Container(
        constraints: BoxConstraints(maxWidth: canvas.width * layer.width),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Color(layer.backgroundColor),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(
          layer.text,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Color(layer.color),
            fontSize: layer.fontSize,
            fontWeight: layer.bold ? FontWeight.w800 : FontWeight.w500,
            height: 1.18,
            shadows: const [Shadow(color: Colors.black87, blurRadius: 7)],
          ),
        ),
      );
    }

    return Positioned(
      left: canvas.width * layer.x,
      top: canvas.height * layer.y,
      child: FractionalTranslation(
        translation: const Offset(-.5, -.5),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => _selectLayer(layer.id),
          onDoubleTap: layer.type == 'text' ? () => _editTextLayer(layer.id) : null,
          onScaleStart: _publishing || _drawMode ? null : (_) => _startLayerGesture(layer.id),
          onScaleUpdate: _publishing || _drawMode ? null : (details) => _updateLayerGesture(layer.id, details, canvas),
          child: Transform.rotate(
            angle: layer.rotation,
            child: Transform.scale(
              scale: layer.scale,
              child: DecoratedBox(
                decoration: selected
                    ? BoxDecoration(border: Border.all(color: Colors.white, width: 1.3))
                    : const BoxDecoration(),
                child: Padding(
                  padding: EdgeInsets.all(selected ? 4 : 0),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSelectedLayerTools() {
    final layer = _selectedLayer;
    if (layer == null) return const SizedBox.shrink();
    const colors = [0xFFFFFFFF, 0xFFFFB3D1, 0xFFD8B4FE, 0xFFB8F4E3, 0xFFFFD166, 0xFF111111];
    return Container(
      color: _studioBg,
      padding: const EdgeInsets.fromLTRB(12, 7, 12, 7),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          if (layer.type == 'text')
            IconButton(
              tooltip: 'Edit text layer',
              onPressed: () => _editTextLayer(layer.id),
              icon: const Icon(Icons.edit_rounded, size: 19),
            ),
          if (layer.type == 'image')
            IconButton(
              tooltip: 'Crop photo layer',
              onPressed: () => _cropSelectedPhoto(layer.id),
              icon: const Icon(Icons.crop_rounded, size: 19),
            ),
          IconButton(tooltip: 'Duplicate layer', onPressed: _duplicateSelected, icon: const Icon(Icons.copy_rounded, size: 19)),
          IconButton(tooltip: 'Send backward', onPressed: () => _moveLayer(false), icon: const Icon(Icons.flip_to_back_rounded, size: 20)),
          IconButton(tooltip: 'Bring forward', onPressed: () => _moveLayer(true), icon: const Icon(Icons.flip_to_front_rounded, size: 20)),
          const Spacer(),
          IconButton(
            tooltip: 'Delete layer',
            onPressed: _deleteSelected,
            icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFFF8A9A), size: 21),
          ),
        ]),
        if (layer.type == 'text') ...[
          Row(children: [
            const Text('Size', style: TextStyle(color: Colors.white70, fontSize: 11)),
            Expanded(
              child: Slider(
                value: layer.fontSize.clamp(14, 66).toDouble(),
                min: 14,
                max: 66,
                onChanged: _publishing ? null : _changeTextSize,
              ),
            ),
            IconButton(
              tooltip: layer.bold ? 'Regular text' : 'Bold text',
              onPressed: _toggleTextBold,
              icon: Icon(Icons.format_bold_rounded, color: layer.bold ? _studioAccent : Colors.white60),
            ),
            IconButton(
              tooltip: 'Toggle text background',
              onPressed: _toggleTextBackground,
              icon: Icon(Icons.format_color_fill_rounded,
                  color: layer.backgroundColor == 0 ? Colors.white60 : _studioAccent),
            ),
          ]),
          Row(children: [
            for (final color in colors)
              GestureDetector(
                onTap: () => _setSelectedTextColor(color),
                child: Container(
                  margin: const EdgeInsets.only(right: 12),
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(color),
                    border: Border.all(
                      color: layer.color == color ? _studioAccent : Colors.white38,
                      width: layer.color == color ? 3 : 1,
                    ),
                  ),
                ),
              ),
          ]),
        ],
      ]),
    );
  }

  Widget _buildCanvas() {
    final media = widget.media[_pageIndex];
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth - 20;
        final maxHeight = constraints.maxHeight - 12;
        final width = (maxHeight * 9 / 16).clamp(1.0, maxWidth).toDouble();
        final height = width * 16 / 9;
        return Center(
          child: SizedBox(
            width: width,
            height: height,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LayoutBuilder(
                builder: (context, canvasConstraints) {
                  final size = canvasConstraints.biggest;
                  return Stack(fit: StackFit.expand, children: [
                    if (_draft.useGradientBackground)
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF24164A), Color(0xFF65418A), Color(0xFFB36B91), Color(0xFF202A50)],
                            stops: [0, .36, .72, 1],
                          ),
                        ),
                      )
                    else
                      _StoryStudioBackground(
                        key: ValueKey('studio-bg-$_pageIndex'),
                        media: media,
                        croppedBytes: _draft.croppedBackground,
                      ),
                    if (_draft.tint != 0)
                      Positioned.fill(child: ColoredBox(color: Color(_draft.tint))),
                    for (final layer in _draft.layers) _buildLayer(layer, size),
                    if (_draft.strokes.isNotEmpty)
                      Positioned.fill(
                        child: IgnorePointer(child: CustomPaint(painter: _StoryStudioStrokePainter(_draft.strokes))),
                      ),
                    if (_drawMode)
                      Positioned.fill(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onPanStart: _publishing ? null : (details) => _startStroke(details, size),
                          onPanUpdate: _publishing ? null : (details) => _extendStroke(details, size),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    if (_initialLayersLoading)
                      const Positioned.fill(
                        child: ColoredBox(color: Color(0x55000000), child: Center(child: CircularProgressIndicator(color: _studioAccent))),
                      ),
                    if (_publishing)
                      const Positioned.fill(
                        child: ColoredBox(
                          color: Color(0x99000000),
                          child: Center(child: CircularProgressIndicator(color: _studioAccent)),
                        ),
                      ),
                    Positioned(
                      right: 9,
                      top: 10,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        _toolButton(Icons.text_fields_rounded, 'Text', _addText),
                        _toolButton(Icons.photo_library_outlined, 'Photo', _addPhotos),
                        _toolButton(Icons.emoji_emotions_outlined, 'Sticker', _openStickers),
                        _toolButton(_drawMode ? Icons.done_rounded : Icons.draw_outlined,
                          _drawMode ? 'Done' : 'Draw',
                          () => setState(() { _drawMode = !_drawMode; _selectedLayerId = null; }),
                          active: _drawMode),
                        _toolButton(Icons.tune_rounded, 'Filter', _cycleFilter),
                        if (!media.isVideo && !_photoCollageMode)
                          _toolButton(Icons.crop_rounded, 'Crop', _cropBackground),
                      ]),
                    ),
                    if (_publishing)
                      Positioned(
                        bottom: 15,
                        left: 12,
                        right: 12,
                        child: Text(
                          'Sharing $_publishedCount of ${widget.media.length}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                        ),
                      ),
                  ]);
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTextEditor() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          const Expanded(
            child: Text('Text layer', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
          ),
          IconButton(
            tooltip: 'Cancel text editing',
            onPressed: () => setState(() => _textEditorOpen = false),
            icon: const Icon(Icons.close_rounded, color: Colors.white70),
          ),
          FilledButton(
            onPressed: _publishing ? null : _saveTextLayer,
            style: FilledButton.styleFrom(backgroundColor: _studioAccent, foregroundColor: _studioBg),
            child: const Text('Done'),
          ),
        ]),
        TextField(
          controller: _textController,
          autofocus: true,
          maxLength: 300,
          minLines: 1,
          maxLines: 3,
          style: const TextStyle(color: Colors.white, fontSize: 16),
          decoration: InputDecoration(
            hintText: 'Write something…',
            hintStyle: const TextStyle(color: Colors.white54),
            filled: true,
            fillColor: Colors.white.withValues(alpha: .07),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
            counterStyle: const TextStyle(color: Colors.white38),
          ),
        ),
      ]),
    );
  }

  Widget _buildBottomPanel() {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (_textEditorOpen) _buildTextEditor(),
      if (!_textEditorOpen && _selectedLayer != null) _buildSelectedLayerTools(),
      if (_drawMode)
        Container(
          padding: const EdgeInsets.fromLTRB(14, 5, 14, 8),
          decoration: BoxDecoration(
            color: const Color(0xB8171720),
            border: Border(top: BorderSide(color: Colors.white.withValues(alpha: .08))),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              const Text('Brush size', style: TextStyle(fontSize: 11, color: Colors.white70)),
              Expanded(
                child: Slider(
                  value: _brushWidth,
                  min: .003,
                  max: .025,
                  onChanged: _publishing ? null : (value) => setState(() => _brushWidth = value),
                ),
              ),
              IconButton(
                tooltip: 'Undo',
                onPressed: _publishing || _strokeUndo.isEmpty ? null : _undoDrawing,
                icon: const Icon(Icons.undo_rounded, size: 20),
              ),
              IconButton(
                tooltip: 'Redo',
                onPressed: _publishing || _strokeRedo.isEmpty ? null : _redoDrawing,
                icon: const Icon(Icons.redo_rounded, size: 20),
              ),
            ]),
            SizedBox(
              height: 34,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final color in const [
                    0xFFFFFFFF, 0xFF111111, 0xFFFFB3D1, 0xFFD8B4FE,
                    0xFFFFD166, 0xFF80DEEA, 0xFF80CBC4, 0xFFA5D6A7,
                    0xFFFFAB91, 0xFFEF9A9A, 0xFFCE93D8, 0xFF9FA8DA,
                    0xFF90CAF9, 0xFF64B5F6, 0xFF4DB6AC, 0xFFFFF176,
                    0xFFFF8A65, 0xFFF48FB1, 0xFFB0BEC5, 0xFF9575CD,
                  ])
                    GestureDetector(
                      onTap: () => setState(() => _brushColor = color),
                      child: Container(
                        width: 25,
                        height: 25,
                        margin: const EdgeInsets.only(right: 10, top: 4),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(color),
                          border: Border.all(
                            color: _brushColor == color ? _studioAccent : Colors.white38,
                            width: _brushColor == color ? 3 : 1,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ]),
        ),
      if (widget.media.length > 1 && !_photoCollageMode)
        SizedBox(
          height: 44,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5),
            scrollDirection: Axis.horizontal,
            itemCount: widget.media.length,
            separatorBuilder: (_, _) => const SizedBox(width: 7),
            itemBuilder: (context, index) => GestureDetector(
              onTap: _publishing ? null : () => setState(() {
                _pageIndex = index;
                _selectedLayerId = null;
                _drawMode = false;
                _strokeUndo = [];
                _strokeRedo = [];
              }),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _pageIndex == index ? _studioAccent : _studioPanel,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Text(
                  '${index + 1}',
                  style: TextStyle(
                    color: _pageIndex == index ? _studioBg : Colors.white70,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 9, 14, 12),
        child: Row(children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _publishing ? null : () => Navigator.of(context).pop(false),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white30),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: const Text('Discard'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: FilledButton.icon(
              onPressed: _publishing || _initialLayersLoading ? null : _publish,
              style: FilledButton.styleFrom(
                backgroundColor: _studioAccent,
                foregroundColor: _studioBg,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: const Icon(Icons.send_rounded, size: 17),
              label: Text(
                _publishing
                    ? 'Sharing…'
                    : _photoCollageMode && widget.media.length > 1
                        ? 'Share collage'
                        : widget.media.length > 1 ? 'Share ${widget.media.length} Stories' : 'Share Story',
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ),
        ]),
      ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: Text(_error!, style: const TextStyle(color: Color(0xFFFF9BA6), fontSize: 11)),
        ),
    ]);
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _studioBg,
      body: SafeArea(
        child: Column(children: [
          SizedBox(
            height: 52,
            child: Row(children: [
              IconButton(
                tooltip: 'Back',
                onPressed: _publishing ? null : () => Navigator.of(context).pop(false),
                icon: const Icon(Icons.close_rounded, color: Colors.white),
              ),
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Story', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800)),
                  Text(
                    _photoCollageMode && widget.media.length > 1
                        ? 'Photo collage · ${widget.media.length} photos'
                        : _photoCollageMode
                            ? 'Move · pinch · rotate your photo'
                            : widget.media.length > 1
                                ? 'Canvas ${_pageIndex + 1} of ${widget.media.length}'
                                : 'Drag · pinch · rotate layers',
                    style: const TextStyle(color: Colors.white54, fontSize: 10),
                  ),
                ]),
              ),
              IconButton(
                tooltip: 'Undo drawing',
                onPressed: _publishing || _strokeUndo.isEmpty ? null : _undoDrawing,
                icon: const Icon(Icons.undo_rounded, color: Colors.white),
              ),
              IconButton(
                tooltip: 'Redo drawing',
                onPressed: _publishing || _strokeRedo.isEmpty ? null : _redoDrawing,
                icon: const Icon(Icons.redo_rounded, color: Colors.white),
              ),
              const SizedBox(width: 5),
            ]),
          ),
          Expanded(child: _buildCanvas()),
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xD9171720),
                  border: Border(top: BorderSide(color: Colors.white.withValues(alpha: .12))),
                ),
                child: _buildBottomPanel(),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}


class _StoryDraft {
  Uint8List? croppedBackground;
  final List<_StoryLayer> layers = [];
  List<_StoryStroke> strokes = [];
  int tint = 0;
  bool useGradientBackground = false;
}

class _StoryLayer {
  final String id;
  final String type;
  final Uint8List? imageBytes;
  final String extension;
  final String mimeType;
  final double aspectRatio;
  final String text;
  final double x;
  final double y;
  final double width;
  final double scale;
  final double rotation;
  final double fontSize;
  final int color;
  final int backgroundColor;
  final bool bold;

  const _StoryLayer({
    required this.id,
    required this.type,
    this.imageBytes,
    this.extension = 'jpg',
    this.mimeType = 'image/jpeg',
    this.aspectRatio = 1,
    this.text = '',
    this.x = .5,
    this.y = .5,
    this.width = .5,
    this.scale = 1,
    this.rotation = 0,
    this.fontSize = 28,
    this.color = 0xFFFFFFFF,
    this.backgroundColor = 0x00000000,
    this.bold = true,
  });

  _StoryLayer copyWith({
    String? id,
    String? type,
    Uint8List? imageBytes,
    String? text,
    double? x,
    double? y,
    double? width,
    double? scale,
    double? rotation,
    double? fontSize,
    int? color,
    int? backgroundColor,
    bool? bold,
  }) => _StoryLayer(
    id: id ?? this.id,
    type: type ?? this.type,
    imageBytes: imageBytes ?? this.imageBytes,
    extension: extension,
    mimeType: mimeType,
    aspectRatio: aspectRatio,
    text: text ?? this.text,
    x: x ?? this.x,
    y: y ?? this.y,
    width: width ?? this.width,
    scale: scale ?? this.scale,
    rotation: rotation ?? this.rotation,
    fontSize: fontSize ?? this.fontSize,
    color: color ?? this.color,
    backgroundColor: backgroundColor ?? this.backgroundColor,
    bold: bold ?? this.bold,
  );
}

class _StoryStroke {
  final int color;
  final double width;
  final List<Offset> points;

  const _StoryStroke({required this.color, required this.width, required this.points});

  _StoryStroke copy() => _StoryStroke(color: color, width: width, points: List.of(points));

  _StoryStroke copyWith({List<Offset>? points}) => _StoryStroke(
    color: color,
    width: width,
    points: points ?? this.points,
  );

  Map<String, dynamic> toOverlay() => {
    'type': 'stroke',
    'color': color,
    'width': width,
    'points': points.map((point) => {'x': point.dx, 'y': point.dy}).toList(growable: false),
  };
}

class _StoryStudioStrokePainter extends CustomPainter {
  final List<_StoryStroke> strokes;
  const _StoryStudioStrokePainter(this.strokes);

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
  bool shouldRepaint(covariant _StoryStudioStrokePainter oldDelegate) => true;
}

class _StoryStudioBackground extends StatefulWidget {
  final GCMediaSelection media;
  final Uint8List? croppedBytes;

  const _StoryStudioBackground({super.key, required this.media, this.croppedBytes});

  @override
  State<_StoryStudioBackground> createState() => _StoryStudioBackgroundState();
}

class _StoryStudioBackgroundState extends State<_StoryStudioBackground> {
  VideoPlayerController? _video;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (widget.media.isVideo) _initializeVideo();
  }

  Future<void> _initializeVideo() async {
    try {
      final controller = VideoPlayerController.file(widget.media.file);
      _video = controller;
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
    _video?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.media.isVideo) {
      final cropped = widget.croppedBytes;
      return cropped == null
          ? Image.file(widget.media.file, fit: BoxFit.cover)
          : Image.memory(cropped, fit: BoxFit.cover);
    }
    final controller = _video;
    if (_failed) {
      return const Center(child: Icon(Icons.video_file_outlined, color: _studioAccent, size: 44));
    }
    if (controller == null || !controller.value.isInitialized) {
      return const Center(child: CircularProgressIndicator(color: _studioAccent));
    }
    return SizedBox.expand(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: controller.value.size.width,
          height: controller.value.size.height,
          child: VideoPlayer(controller),
        ),
      ),
    );
  }
}
