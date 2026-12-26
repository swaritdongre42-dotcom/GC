import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

/// Lightweight, on-device photo editor used before GC image uploads.
class GCImageEditorPage extends StatefulWidget {
  final Uint8List bytes;
  final double aspectRatio;
  final String title;

  const GCImageEditorPage({
    super.key,
    required this.bytes,
    required this.aspectRatio,
    required this.title,
  });

  @override
  State<GCImageEditorPage> createState() => _GCImageEditorPageState();
}

class _GCImageEditorPageState extends State<GCImageEditorPage> {
  int _quarterTurns = 0;
  bool _flipHorizontal = false;
  double _ratio = 0;
  double _cropX = 0.5;
  double _cropY = 0.5;
  double _sourceRatio = 1;
  double _freeWidth = 0.86;
  double _freeHeight = 0.86;

  @override
  void initState() {
    super.initState();
    _ratio = widget.aspectRatio;
    final decoded = img.decodeImage(widget.bytes);
    if (decoded != null) _sourceRatio = decoded.width / decoded.height;
  }

  void _save() {
    try {
      var decoded = img.decodeImage(widget.bytes);
      if (decoded == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This image could not be edited.')),
        );
        return;
      }
      decoded = img.bakeOrientation(decoded);
      if (_quarterTurns != 0) {
        decoded = img.copyRotate(decoded, angle: _quarterTurns * 90);
      }
      if (_flipHorizontal) decoded = img.flipHorizontal(decoded);

      final sourceRatio = decoded.width / decoded.height;
      var cropWidth = decoded.width;
      var cropHeight = decoded.height;
      if (_ratio == 0) {
        cropWidth = (decoded.width * _freeWidth).round().clamp(1, decoded.width).toInt();
        cropHeight = (decoded.height * _freeHeight).round().clamp(1, decoded.height).toInt();
      } else if (sourceRatio > _ratio) {
        cropWidth = (decoded.height * _ratio).round().clamp(1, decoded.width).toInt();
      } else if (sourceRatio < _ratio) {
        cropHeight = (decoded.width / _ratio).round().clamp(1, decoded.height).toInt();
      }
      final x = ((decoded.width - cropWidth) * _cropX).round().clamp(0, decoded.width - cropWidth).toInt();
      final y = ((decoded.height - cropHeight) * _cropY).round().clamp(0, decoded.height - cropHeight).toInt();
      final cropped = img.copyCrop(
        decoded,
        x: x,
        y: y,
        width: cropWidth,
        height: cropHeight,
      );
      Navigator.of(context).pop(Uint8List.fromList(img.encodeJpg(cropped, quality: 90)));
    } catch (_) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('GC could not process this image. Try another photo.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090912),
      appBar: AppBar(
        backgroundColor: const Color(0xFF090912),
        title: Text(widget.title),
        actions: [
          TextButton(
            onPressed: _save,
            child: const Text('Done', style: TextStyle(color: Color(0xFFD8B4FE), fontWeight: FontWeight.w800)),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final sourceRatio = _quarterTurns.isOdd ? 1 / _sourceRatio : _sourceRatio;
                      final ratio = _ratio > 0 ? _ratio : sourceRatio * _freeWidth / _freeHeight;
                      final cropFractionX = _ratio == 0
                          ? _freeWidth
                          : sourceRatio > ratio ? ratio / sourceRatio : 1.0;
                      final cropFractionY = _ratio == 0
                          ? _freeHeight
                          : sourceRatio < ratio ? sourceRatio / ratio : 1.0;
                      final cropScale = _ratio == 0
                          ? (sourceRatio > ratio ? 1 / _freeHeight : 1 / _freeWidth)
                          : (sourceRatio > ratio ? sourceRatio / ratio : ratio / sourceRatio);
                      return AspectRatio(
                        aspectRatio: ratio,
                        child: GestureDetector(
                          onPanUpdate: (details) {
                            setState(() {
                              final overflowX = constraints.maxWidth * (1 - cropFractionX);
                              final overflowY = constraints.maxHeight * (1 - cropFractionY);
                              if (overflowX > 0) {
                                _cropX = (_cropX - details.delta.dx / overflowX).clamp(0.0, 1.0).toDouble();
                              }
                              if (overflowY > 0) {
                                _cropY = (_cropY - details.delta.dy / overflowY).clamp(0.0, 1.0).toDouble();
                              }
                            });
                          },
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(18),
                            child: ColoredBox(
                              color: const Color(0xFF171625),
                              child: RotatedBox(
                                quarterTurns: _quarterTurns,
                                child: Transform.scale(
                                  scaleX: cropScale * (_flipHorizontal ? -1 : 1),
                                  scaleY: cropScale,
                                  child: Image.memory(
                                    widget.bytes,
                                    fit: BoxFit.cover,
                                    alignment: Alignment(_cropX * 2 - 1, _cropY * 2 - 1),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 22),
              child: Column(
                children: [
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Crop ratio', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      _ratioButton('Free', 0),
                      _ratioButton('Original', widget.aspectRatio),
                      _ratioButton('Square', 1),
                      _ratioButton('4:5', 4 / 5),
                      _ratioButton('16:9', 16 / 9),
                    ],
                  ),
                  if (_ratio == 0) ...[
                    const SizedBox(height: 8),
                    Row(children: [
                      const SizedBox(width: 42, child: Text('Width', style: TextStyle(color: Colors.white60, fontSize: 11))),
                      Expanded(child: Slider(
                        value: _freeWidth,
                        min: 0.2,
                        max: 1,
                        onChanged: (value) => setState(() => _freeWidth = value),
                        activeColor: const Color(0xFFD8B4FE),
                      )),
                    ]),
                    Row(children: [
                      const SizedBox(width: 42, child: Text('Height', style: TextStyle(color: Colors.white60, fontSize: 11))),
                      Expanded(child: Slider(
                        value: _freeHeight,
                        min: 0.2,
                        max: 1,
                        onChanged: (value) => setState(() => _freeHeight = value),
                        activeColor: const Color(0xFFD8B4FE),
                      )),
                    ]),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      IconButton.filledTonal(
                        tooltip: 'Rotate left',
                        onPressed: () => setState(() => _quarterTurns = (_quarterTurns + 3) % 4),
                        icon: const Icon(Icons.rotate_left_rounded),
                      ),
                      IconButton.filledTonal(
                        tooltip: 'Rotate right',
                        onPressed: () => setState(() => _quarterTurns = (_quarterTurns + 1) % 4),
                        icon: const Icon(Icons.rotate_right_rounded),
                      ),
                      IconButton.filledTonal(
                        tooltip: 'Flip horizontally',
                        onPressed: () => setState(() => _flipHorizontal = !_flipHorizontal),
                        icon: const Icon(Icons.flip_rounded),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _ratioButton(String label, double value) {
    final selected = _ratio == value;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => setState(() {
        _ratio = value;
      }),
      selectedColor: const Color(0xFF6333C9),
      labelStyle: TextStyle(color: selected ? Colors.white : Colors.white70),
    );
  }
}
