/// Device-local drafts for GC posts and reels.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

class GCContentDraft {
  final String id;
  final String contentType;
  final String caption;
  final String? mediaFilePath;
  final String? extension;
  final String? mimeType;
  final String? fileName;
  final DateTime updatedAt;

  const GCContentDraft({
    required this.id,
    required this.contentType,
    required this.caption,
    required this.mediaFilePath,
    required this.extension,
    required this.mimeType,
    required this.fileName,
    required this.updatedAt,
  });

  bool get isReel => contentType == 'reel';

  factory GCContentDraft.fromMap(Map<String, dynamic> map) => GCContentDraft(
    id: map['id'] as String,
    contentType: map['content_type'] as String,
    caption: map['caption'] as String? ?? '',
    mediaFilePath: map['media_file_path'] as String?,
    extension: map['extension'] as String?,
    mimeType: map['mime_type'] as String?,
    fileName: map['file_name'] as String?,
    updatedAt: DateTime.tryParse(map['updated_at'] as String? ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'content_type': contentType,
    'caption': caption,
    'media_file_path': mediaFilePath,
    'extension': extension,
    'mime_type': mimeType,
    'file_name': fileName,
    'updated_at': updatedAt.toIso8601String(),
  };
}

class GCContentDraftStore {
  GCContentDraftStore._();

  static Future<Directory> _directory() async {
    final root = await getApplicationSupportDirectory();
    final directory = Directory('${root.path}/gc_content_drafts');
    if (!await directory.exists()) await directory.create(recursive: true);
    return directory;
  }

  static Future<File> _indexFile() async {
    final directory = await _directory();
    return File('${directory.path}/drafts.json');
  }

  static String _newId() {
    final suffix = Random.secure().nextInt(1 << 32).toRadixString(16);
    return '${DateTime.now().microsecondsSinceEpoch}_$suffix';
  }

  static String _safeExtension(String value) {
    final cleaned = value.toLowerCase().replaceAll('.', '').replaceAll(RegExp(r'[^a-z0-9]'), '');
    return cleaned.isEmpty ? 'bin' : cleaned;
  }

  static Future<List<GCContentDraft>> loadAll() async {
    try {
      final file = await _indexFile();
      if (!await file.exists()) return const [];
      final decoded = jsonDecode(await file.readAsString()) as List<dynamic>;
      final drafts = decoded.map((row) => GCContentDraft.fromMap(
        Map<String, dynamic>.from(row as Map),
      )).toList();
      drafts.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return drafts;
    } catch (_) {
      return const [];
    }
  }

  static Future<GCContentDraft> save({
    String? id,
    required String contentType,
    required String caption,
    File? sourceFile,
    Uint8List? mediaBytes,
    String? extension,
    String? mimeType,
    String? fileName,
  }) async {
    if (contentType != 'post' && contentType != 'reel') {
      throw ArgumentError('Draft type must be a post or reel.');
    }
    final drafts = await loadAll();
    GCContentDraft? existing;
    if (id != null) {
      for (final item in drafts) {
        if (item.id == id) {
          existing = item;
          break;
        }
      }
    }
    final draftId = id ?? _newId();
    final directory = await _directory();
    String? savedPath = existing?.mediaFilePath;

    if (sourceFile != null || mediaBytes != null) {
      final ext = _safeExtension(extension ?? 'bin');
      final destination = File('${directory.path}/$draftId.$ext');
      final temporary = File('${destination.path}.tmp');
      if (sourceFile != null) {
        await sourceFile.copy(temporary.path);
      } else {
        await temporary.writeAsBytes(mediaBytes!, flush: true);
      }
      if (await destination.exists()) await destination.delete();
      await temporary.rename(destination.path);
      savedPath = destination.path;
      final oldPath = existing?.mediaFilePath;
      if (oldPath != null && oldPath != savedPath) {
        try {
          final oldFile = File(oldPath);
          if (await oldFile.exists()) await oldFile.delete();
        } catch (_) {}
      }
    }

    final draft = GCContentDraft(
      id: draftId,
      contentType: contentType,
      caption: caption.trim(),
      mediaFilePath: savedPath,
      extension: extension ?? existing?.extension,
      mimeType: mimeType ?? existing?.mimeType,
      fileName: fileName ?? existing?.fileName,
      updatedAt: DateTime.now(),
    );
    final next = [
      draft,
      ...drafts.where((item) => item.id != draftId),
    ];
    final indexFile = await _indexFile();
    final temporaryIndex = File('${indexFile.path}.tmp');
    await temporaryIndex.writeAsString(
      jsonEncode(next.map((item) => item.toMap()).toList()),
      flush: true,
    );
    if (await indexFile.exists()) await indexFile.delete();
    await temporaryIndex.rename(indexFile.path);
    return draft;
  }

  static Future<void> delete(String id) async {
    final drafts = await loadAll();
    final matches = drafts.where((item) => item.id == id);
    if (matches.isEmpty) return;
    final draft = matches.first;
    final next = drafts.where((item) => item.id != id).toList(growable: false);
    final indexFile = await _indexFile();
    final temporaryIndex = File('${indexFile.path}.tmp');
    await temporaryIndex.writeAsString(
      jsonEncode(next.map((item) => item.toMap()).toList()),
      flush: true,
    );
    if (await indexFile.exists()) await indexFile.delete();
    await temporaryIndex.rename(indexFile.path);
    final path = draft.mediaFilePath;
    if (path != null) {
      try {
        final media = File(path);
        if (await media.exists()) await media.delete();
      } catch (_) {}
    }
  }
}
