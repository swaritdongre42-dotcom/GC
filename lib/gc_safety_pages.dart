import 'package:flutter/material.dart';

import 'gc_safety_backend.dart';

const _reportSurface = Color(0xFF171625);
const _reportAccent = Color(0xFFD8B4FE);

/// Opens the same private report flow for profile and post reports.
Future<void> showGCReportDialog(
  BuildContext context, {
  String? targetUserId,
  String? postId,
  String? storyId,
  required String title,
}) async {
  final detailsController = TextEditingController();
  var reason = 'spam';
  final messenger = ScaffoldMessenger.of(context);

  final result = await showDialog<Map<String, String>>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) => AlertDialog(
        backgroundColor: _reportSurface,
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Choose the reason that best describes the issue. Reports are private.',
              style: TextStyle(color: Colors.white70, height: 1.4),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: reason,
              dropdownColor: _reportSurface,
              decoration: InputDecoration(
                labelText: 'Reason',
                filled: true,
                fillColor: const Color(0xFF211B35),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
              items: const [
                DropdownMenuItem(value: 'spam', child: Text('Spam or misleading')),
                DropdownMenuItem(value: 'harassment', child: Text('Harassment or bullying')),
                DropdownMenuItem(value: 'impersonation', child: Text('Impersonation')),
                DropdownMenuItem(value: 'inappropriate_content', child: Text('Inappropriate content')),
                DropdownMenuItem(value: 'other', child: Text('Something else')),
              ],
              onChanged: (value) {
                if (value != null) setDialogState(() => reason = value);
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: detailsController,
              maxLength: 1000,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: 'Additional details (optional)',
                alignLabelWithHint: true,
                filled: true,
                fillColor: const Color(0xFF211B35),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _reportAccent, foregroundColor: const Color(0xFF090912)),
            onPressed: () => Navigator.of(dialogContext).pop({
              'reason': reason,
              'details': detailsController.text,
            }),
            child: const Text('Submit report'),
          ),
        ],
      ),
    ),
  );
  detailsController.dispose();
  if (result == null || !context.mounted) return;

  try {
    await GCSafetyBackend.submitReport(
      targetUserId: targetUserId,
      postId: postId,
      storyId: storyId,
      reason: result['reason'] ?? 'other',
      details: result['details'] ?? '',
    );
    if (!context.mounted) return;
    messenger.showSnackBar(
      const SnackBar(content: Text('Report submitted. Thank you for helping keep GC safe.')),
    );
  } catch (error) {
    if (!context.mounted) return;
    messenger.showSnackBar(
      SnackBar(content: Text('Could not submit this report: $error')),
    );
  }
}
