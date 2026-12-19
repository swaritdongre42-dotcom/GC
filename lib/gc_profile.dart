/// Profile model and input validation for GC.
///
/// This file is plain Dart on purpose (no Flutter or Supabase imports), so the
/// rules here are easy to unit test and match the constraints in
/// `gc_profiles.sql`.
library;

/// A row of `public.profiles`.
class GCProfile {
  final String id;
  final String username;
  final String fullName;
  final String bio;
  final String? avatarUrl;
  final String? bannerUrl;
  final String bannerStyle;
  final bool isPrivate;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const GCProfile({
    required this.id,
    required this.username,
    required this.fullName,
    this.bio = '',
    this.avatarUrl,
    this.bannerUrl,
    this.bannerStyle = 'aurora',
    this.isPrivate = false,
    this.createdAt,
    this.updatedAt,
  });

  factory GCProfile.fromMap(Map<String, dynamic> map) {
    return GCProfile(
      id: map['id'] as String,
      username: (map['username'] as String?) ?? '',
      fullName: (map['full_name'] as String?) ?? '',
      bio: (map['bio'] as String?) ?? '',
      avatarUrl: map['avatar_url'] as String?,
      bannerUrl: map['banner_url'] as String?,
      bannerStyle: (map['banner_style'] as String?) ?? 'aurora',
      isPrivate: map['is_private'] as bool? ?? false,
      createdAt: _parseDate(map['created_at']),
      updatedAt: _parseDate(map['updated_at']),
    );
  }

  static DateTime? _parseDate(Object? value) =>
      value is String ? DateTime.tryParse(value) : null;

  /// `@username`, as shown on the profile screen.
  String get handle => '@$username';

  /// First word of the display name, used for the Home greeting.
  String get firstName {
    final parts = fullName.trim().split(RegExp(r'\s+'));
    return parts.first.isEmpty ? username : parts.first;
  }

  /// Up to two initials for the avatar circle.
  String get initials {
    final letters = fullName
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part[0].toUpperCase())
        .join();
    return letters.isEmpty ? '?' : letters;
  }
}

/// Client-side validation. Every method returns an error message, or `null`
/// when the value is acceptable. The database enforces the same rules again.
class GCValidators {
  GCValidators._();

  static const int minPasswordLength = 8;
  // Supabase Auth (bcrypt) rejects passwords longer than 72 bytes.
  static const int maxPasswordLength = 72;
  static const int minUsernameLength = 3;
  static const int maxUsernameLength = 24;
  static const int maxNameLength = 40;
  static const int maxBioLength = 120;

  static final RegExp _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');
  static final RegExp _usernamePattern = RegExp(r'^[a-z0-9_.]+$');

  static String normalizeEmail(String raw) => raw.trim().toLowerCase();

  /// Trims, drops leading `@` characters and lower-cases. Inner spaces are kept
  /// so [username] can reject them instead of silently rewriting the input.
  static String normalizeUsername(String raw) =>
      raw.trim().replaceAll(RegExp(r'^@+'), '').toLowerCase();

  static String? email(String raw) {
    final value = normalizeEmail(raw);
    if (value.isEmpty) return 'Enter your email address.';
    if (!_emailPattern.hasMatch(value)) {
      return 'That doesn’t look like a valid email address.';
    }
    return null;
  }

  /// Rules for choosing a new password (used when creating an account).
  static String? newPassword(String value) {
    if (value.length < minPasswordLength) {
      return 'Use at least $minPasswordLength characters for your GC password.';
    }
    if (value.length > maxPasswordLength) {
      return 'Passwords can be at most $maxPasswordLength characters.';
    }
    return null;
  }

  /// Sign-in only checks that something was typed; the server decides whether
  /// it is correct.
  static String? existingPassword(String value) =>
      value.isEmpty ? 'Enter your password.' : null;

  static String? confirmPassword(String password, String confirmation) =>
      password == confirmation ? null : 'The passwords do not match.';

  static String? fullName(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return 'Add a display name to continue.';
    if (value.length > maxNameLength) {
      return 'Display names can be at most $maxNameLength characters.';
    }
    return null;
  }

  /// Validates a username after [normalizeUsername] has been applied.
  static String? username(String raw) {
    final value = normalizeUsername(raw);
    if (value.isEmpty) return 'Choose a username to continue.';
    if (value.length < minUsernameLength) {
      return 'Your username must contain at least $minUsernameLength characters.';
    }
    if (value.length > maxUsernameLength) {
      return 'Usernames can be at most $maxUsernameLength characters.';
    }
    if (!_usernamePattern.hasMatch(value)) {
      return 'Use only letters, numbers, dots and underscores (no spaces).';
    }
    return null;
  }

  static String? bio(String raw) {
    if (raw.trim().length > maxBioLength) {
      return 'Your bio can be at most $maxBioLength characters.';
    }
    return null;
  }
}
