import 'package:flutter_test/flutter_test.dart';
import 'package:gc/gc_profile.dart';

void main() {
  group('GCProfile account visibility', () {
    test('defaults legacy profile rows to public', () {
      final profile = GCProfile.fromMap({
        'id': 'user-1',
        'username': 'sample',
        'full_name': 'Sample User',
        'bio': '',
        'avatar_url': null,
      });
      expect(profile.isPrivate, isFalse);
    });

    test('reads private account state from the database row', () {
      final profile = GCProfile.fromMap({
        'id': 'user-2',
        'username': 'private_user',
        'full_name': 'Private User',
        'bio': '',
        'avatar_url': null,
        'is_private': true,
      });
      expect(profile.isPrivate, isTrue);
    });
  });
}
