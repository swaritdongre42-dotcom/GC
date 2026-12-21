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

  @override
  void initState() {
    super.initState();
    _ratio = widget.aspectRatio;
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
      if (sourceRatio > _ratio) {
        cropWidth = (decoded.height * _ratio).round().clamp(1, decoded.width);
      } else {
        cropHeight = (decoded.width / _ratio).round().clamp(1, decoded.height);
      }
      final x = ((decoded.width - cropWidth) / 2).round();
      final y = ((decoded.height - cropHeight) / 2).round();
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
                  child: AspectRatio(
                    aspectRatio: _ratio,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: ColoredBox(
                        color: const Color(0xFF171625),
                        child: RotatedBox(
                          quarterTurns: _quarterTurns,
                          child: Transform(
                            alignment: Alignment.center,
                            transform: Matrix4.identity()..scale(_flipHorizontal ? -1.0 : 1.0, 1.0),
                            child: Image.memory(widget.bytes, fit: BoxFit.cover),
                          ),
                        ),
                      ),
                    ),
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
                      _ratioButton('Original', 0),
                      _ratioButton('Square', 1),
                      _ratioButton('4:5', 4 / 5),
                      _ratioButton('16:9', 16 / 9),
                    ],
                  ),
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
    final selected = _ratio == (value == 0 ? widget.aspectRatio : value);
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => setState(() {
        if (value == 0) {
          _ratio = widget.aspectRatio;
        } else {
          _ratio = value;
        }
      }),
      selectedColor: const Color(0xFF6333C9),
      labelStyle: TextStyle(color: selected ? Colors.white : Colors.white70),
    );
  }
}
