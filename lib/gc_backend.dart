/// GC's connection to Supabase: configuration, authentication and profiles.
///
/// Only the project URL and the PUBLISHABLE key are used here. The publishable
/// key is designed to ship inside apps; what protects the data is Row Level
/// Security (see gc_profiles.sql). Never put a secret / service-role key in
/// this app.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'gc_profile.dart';

/// Where GC finds its Supabase project.
///
/// The defaults are the GC project. Override them without editing code using
/// `--dart-define=SUPABASE_URL=...` and `--dart-define=SUPABASE_PUBLISHABLE_KEY=...`.
class GCBackendConfig {
  GCBackendConfig._();

  static const String url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://avxfndjislrrebheeuzk.supabase.co',
  );

  static const String publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_IL-suWBqj5515lF0A-9gNw_GuAFqeXQ',
  );

  /// Optional deep link that confirmation emails should open, for example
  /// `gc://login-callback`. Empty means "use the Site URL set in Supabase".
  static const String emailRedirect = String.fromEnvironment('GC_EMAIL_REDIRECT');

  /// Basic guard: new-style Supabase secret keys start with `sb_secret_`.
  static bool get looksLikeSecretKey => publishableKey.startsWith('sb_secret_');

  static bool get isConfigured =>
      url.startsWith('https://') &&
      url.endsWith('.supabase.co') &&
      publishableKey.isNotEmpty &&
      !looksLikeSecretKey;
}

enum GCErrorKind {
  generic,
  network,
  invalidCredentials,
  emailNotConfirmed,
  emailExists,
  weakPassword,
  rateLimited,
  signUpDisabled,
  notSignedIn,
  usernameTaken,
  profileExists,
  profileMissing,
  setupMissing,
}

/// An error that is already worded for the person using the app.
class GCException implements Exception {
  final GCErrorKind kind;
  final String message;
  final Object? cause;

  const GCException(this.kind, this.message, {this.cause});

  @override
  String toString() => 'GCException($kind): $message';
}

/// All calls to Supabase go through this class so the screens stay simple.
class GCBackend {
  GCBackend._();

  static const String _profileColumns =
      'id, username, full_name, bio, avatar_url, banner_url, banner_style, is_private, created_at, updated_at';

  static bool _initialized = false;

  /// Why [init] failed, if it did. Shown by the app instead of a fake login.
  static String? initError;

  static bool get isReady => _initialized;

  /// Must complete before anything else in this class is used. It also restores
  /// a previously saved session from the device.
  static Future<void> init() async {
    if (_initialized) return;
    initError = null;

    if (GCBackendConfig.looksLikeSecretKey) {
      initError = 'A Supabase secret key was supplied. GC only accepts the '
          'publishable key; secret keys must never be inside a mobile app.';
      return;
    }
    if (!GCBackendConfig.isConfigured) {
      initError = 'The Supabase URL or publishable key is missing or malformed.';
      return;
    }

    try {
      await Supabase.initialize(
        url: GCBackendConfig.url,
        publishableKey: GCBackendConfig.publishableKey,
      );
      _initialized = true;
    } catch (error, stackTrace) {
      debugPrint('GC: Supabase.initialize failed: $error\n$stackTrace');
      initError = 'GC could not start its backend connection ($error).';
    }
  }

  static SupabaseClient get _client => Supabase.instance.client;

  /// The signed-in user, restored from the device on a cold start.
  static User? get currentUser => _initialized ? _client.auth.currentUser : null;

  /// Emits whenever the user signs in or out or the session changes. Errors
  /// (for example a failed background token refresh) arrive as stream errors,
  /// so listeners must supply `onError`.
  static Stream<AuthState> get authChanges => _client.auth.onAuthStateChange;

  static String? get _redirectOrNull =>
      GCBackendConfig.emailRedirect.isEmpty ? null : GCBackendConfig.emailRedirect;

  // ---------------------------------------------------------------- auth ----

  /// Creates an account. Returns `true` when the user is signed in right away
  /// (email confirmation is off in Supabase) and `false` when they must confirm
  /// their email first.
  static Future<bool> signUp({
    required String email,
    required String password,
  }) async {
    final response = await _guard(
      () => _client.auth.signUp(
        email: email,
        password: password,
        emailRedirectTo: _redirectOrNull,
      ),
    );

    // With email confirmation on, Supabase answers a sign-up for an address
    // that is already registered with an "obfuscated" user that has no
    // identities, instead of an error (to avoid revealing which emails exist).
    final identities = response.user?.identities;
    if (response.session == null && identities != null && identities.isEmpty) {
      throw const GCException(
        GCErrorKind.emailExists,
        'This email may already have a GC account. Try signing in instead, '
        'or request a new confirmation email if you never confirmed it.',
      );
    }
    return response.session != null;
  }

  static Future<void> signIn({
    required String email,
    required String password,
  }) async {
    await _guard(
      () => _client.auth.signInWithPassword(email: email, password: password),
    );
  }

  static Future<void> resendConfirmation(String email) async {
    await _guard(
      () => _client.auth.resend(
        type: OtpType.signup,
        email: email,
        emailRedirectTo: _redirectOrNull,
      ),
    );
  }

  /// Signs out. The saved session on this device is cleared first, so the app
  /// returns to the sign-in screen even if the server cannot be reached; only
  /// the final server-side revoke can then fail.
  static Future<void> signOut() => _guard(() => _client.auth.signOut());

  /// Deletes the authenticated account through a server-side Edge Function.
  /// The service-role key is never shipped in the Flutter application.
  static Future<void> deleteAccount() => _guard(() async {
    final user = currentUser;
    if (user == null) {
      throw const GCException(GCErrorKind.notSignedIn, 'Please sign in again before deleting your account.');
    }
    await _client.functions.invoke('gc-delete-account');
    // The function deletes the auth user. Clear this device's session too;
    // AuthGate then returns to the signed-out flow.
    await _client.auth.signOut();
  });

  // ------------------------------------------------------------ profiles ----

  /// Returns `null` only when the request succeeded and the user has no
  /// profile yet. Failures throw, so a network problem is never mistaken for
  /// "no profile" (which would send the user to create a duplicate).
  static Future<File> _profileCacheFile(String userId) async {
    final root = await getApplicationSupportDirectory();
    final directory = Directory('${root.path}/gc_profile_cache');
    if (!await directory.exists()) await directory.create(recursive: true);
    return File('${directory.path}/$userId.json');
  }

  static Future<void> _saveProfileLocally(GCProfile profile) async {
    try {
      final file = await _profileCacheFile(profile.id);
      await file.writeAsString(jsonEncode({
        'id': profile.id,
        'username': profile.username,
        'full_name': profile.fullName,
        'bio': profile.bio,
        'avatar_url': profile.avatarUrl,
        'banner_url': profile.bannerUrl,
        'banner_style': profile.bannerStyle,
        'is_private': profile.isPrivate,
        'created_at': profile.createdAt?.toIso8601String(),
        'updated_at': profile.updatedAt?.toIso8601String(),
      }), flush: true);
    } catch (_) {
      // Local caching is best-effort and must not block profile updates.
    }
  }

  static Future<void> cacheProfileForOffline(GCProfile profile) => _saveProfileLocally(profile);

  static Future<GCProfile?> _readProfileLocally(String userId) async {
    try {
      final file = await _profileCacheFile(userId);
      if (!await file.exists()) return null;
      return GCProfile.fromMap(Map<String, dynamic>.from(jsonDecode(await file.readAsString()) as Map));
    } catch (_) {
      return null;
    }
  }

  static Future<GCProfile?> fetchProfile(String userId) async {
    try {
      final profile = await _guard(() async {
        final row = await _client
            .from('profiles')
            .select(_profileColumns)
            .eq('id', userId)
            .maybeSingle();
        return row == null ? null : GCProfile.fromMap(row);
      });
      if (profile != null) await _saveProfileLocally(profile);
      return profile;
    } catch (_) {
      final cached = await _readProfileLocally(userId);
      if (cached != null) return cached;
      rethrow;
    }
  }

  static Future<GCProfile> createProfile({
    required String userId,
    required String username,
    required String fullName,
    String bio = '',
  }) async {
    try {
      return await _guard(() async {
        final row = await _client
            .from('profiles')
            .insert({
              'id': userId,
              'username': username,
              'full_name': fullName,
              'bio': bio,
            })
            .select(_profileColumns)
            .single();
        return GCProfile.fromMap(row);
      });
    } on GCException catch (error) {
      // The profile already exists (for example an earlier attempt succeeded
      // but its answer was lost). Use it instead of creating a second one.
      if (error.kind == GCErrorKind.profileExists) {
        final existing = await fetchProfile(userId);
        if (existing != null) return existing;
      }
      rethrow;
    }
  }

  static Future<GCProfile> updateProfile({
    required String userId,
    required String username,
    required String fullName,
    required String bio,
  }) {
    return _guard(() async {
      final row = await _client
          .from('profiles')
          .update({'username': username, 'full_name': fullName, 'bio': bio})
          .eq('id', userId)
          .select(_profileColumns)
          .maybeSingle();
      if (row == null) {
        throw const GCException(
          GCErrorKind.profileMissing,
          'Your profile could not be found, so nothing was saved. '
          'Restart GC and try again.',
        );
      }
      return GCProfile.fromMap(row);
    });
  }

  static Future<void> setAccountVisibility({required bool isPrivate}) async {
    await _guard(() async {
      await _client.rpc('gc_set_account_visibility', params: {'make_private': isPrivate});
    });
  }

  /// Uploads a new avatar to the public GC avatar bucket and saves its URL.
  /// The object path is scoped to the signed-in user's own UUID folder.
  static Future<GCProfile> uploadAvatar({
    required String userId,
    required Uint8List bytes,
    required String extension,
  }) {
    return _guard(() async {
      if (currentUser?.id != userId) {
        throw const GCException(
          GCErrorKind.notSignedIn,
          'Please sign in again before changing your profile photo.',
        );
      }
      if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
        throw const GCException(
          GCErrorKind.generic,
          'Choose an image smaller than 5 MB.',
        );
      }

      final normalizedExtension = extension.toLowerCase().replaceAll('.', '');
      const mimeTypes = <String, String>{
        'jpg': 'image/jpeg',
        'jpeg': 'image/jpeg',
        'png': 'image/png',
        'webp': 'image/webp',
        'heic': 'image/heic',
        'heif': 'image/heif',
      };
      final contentType = mimeTypes[normalizedExtension];
      if (contentType == null) {
        throw const GCException(
          GCErrorKind.generic,
          'Choose a JPG, PNG, WebP or HEIC image.',
        );
      }

      final path = '$userId/avatar-${DateTime.now().microsecondsSinceEpoch}.$normalizedExtension';
      await _client.storage.from('gc-avatars').uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(
              contentType: contentType,
              cacheControl: '3600',
              upsert: false,
            ),
          );
      final publicUrl = _client.storage.from('gc-avatars').getPublicUrl(path);
      return _saveAvatarUrl(userId, publicUrl);
    });
  }

  /// Removes the current avatar URL from the profile. Old objects are left
  /// untouched so a failed profile update can never destroy the current image.
  static Future<GCProfile> removeAvatar(String userId) {
    return _guard(() async {
      if (currentUser?.id != userId) {
        throw const GCException(
          GCErrorKind.notSignedIn,
          'Please sign in again before changing your profile photo.',
        );
      }
      return _saveAvatarUrl(userId, null);
    });
  }

  static Future<GCProfile> _saveAvatarUrl(String userId, String? avatarUrl) async {
    final row = await _client
        .from('profiles')
        .update({'avatar_url': avatarUrl})
        .eq('id', userId)
        .select(_profileColumns)
        .maybeSingle();
    if (row == null) {
      throw const GCException(
        GCErrorKind.profileMissing,
        'Your profile could not be found. Restart GC and try again.',
      );
    }
    return GCProfile.fromMap(row);
  }

  /// Saves one of GC's built-in profile banner designs.
  static Future<GCProfile> setProfileBannerStyle({
    required String userId,
    required String style,
  }) {
    const allowed = {'aurora', 'violet', 'sunset', 'ocean', 'mono'};
    return _guard(() async {
      if (currentUser?.id != userId) {
        throw const GCException(GCErrorKind.notSignedIn, 'Please sign in again before changing your profile banner.');
      }
      if (!allowed.contains(style)) {
        throw const GCException(GCErrorKind.generic, 'That profile banner design is not available.');
      }
      final row = await _client.from('profiles')
          .update({'banner_url': null, 'banner_style': style})
          .eq('id', userId).select(_profileColumns).maybeSingle();
      if (row == null) {
        throw const GCException(GCErrorKind.profileMissing, 'Your profile could not be found. Restart GC and try again.');
      }
      return GCProfile.fromMap(row);
    });
  }

  /// Uploads a custom banner image and makes it the user's active banner.
  static Future<GCProfile> uploadProfileBanner({
    required String userId,
    required Uint8List bytes,
    required String extension,
  }) {
    return _guard(() async {
      if (currentUser?.id != userId) {
        throw const GCException(GCErrorKind.notSignedIn, 'Please sign in again before changing your profile banner.');
      }
      if (bytes.isEmpty || bytes.length > 8 * 1024 * 1024) {
        throw const GCException(GCErrorKind.generic, 'Choose a banner image smaller than 8 MB.');
      }
      final normalized = extension.toLowerCase().replaceAll('.', '');
      const mimeTypes = <String, String>{
        'jpg': 'image/jpeg', 'jpeg': 'image/jpeg',
        'png': 'image/png', 'webp': 'image/webp',
      };
      final contentType = mimeTypes[normalized];
      if (contentType == null) {
        throw const GCException(GCErrorKind.generic, 'Choose a JPG, PNG or WebP image.');
      }
      final path = '$userId/banner-${DateTime.now().microsecondsSinceEpoch}.$normalized';
      await _client.storage.from('gc-profile-banners').uploadBinary(
        path, bytes,
        fileOptions: FileOptions(contentType: contentType, cacheControl: '3600', upsert: false),
      );
      final url = _client.storage.from('gc-profile-banners').getPublicUrl(path);
      final row = await _client.from('profiles')
          .update({'banner_url': url})
          .eq('id', userId).select(_profileColumns).maybeSingle();
      if (row == null) {
        throw const GCException(GCErrorKind.profileMissing, 'Your profile could not be found. Restart GC and try again.');
      }
      return GCProfile.fromMap(row);
    });
  }

  /// Returns the profile to its built-in default banner.
  static Future<GCProfile> removeProfileBanner(String userId) =>
      setProfileBannerStyle(userId: userId, style: 'aurora');

  /// Searches public profiles by username or display name.
  /// Search is available only to signed-in users through the authenticated
  /// client; the database RLS policy exposes profile fields, never auth emails.
  static Future<List<GCProfile>> searchProfiles(
    String rawQuery, {
    String? excludeUserId,
  }) {
    final query = rawQuery.trim().replaceAll(
      RegExp(r'[%_,()\\]'),
      ' ',
    ).trim();
    if (query.length < 2) return Future.value(const <GCProfile>[]);

    return _guard(() async {
      var usernameQuery = _client
          .from('profiles')
          .select(_profileColumns)
          .ilike('username', '%$query%');
      var nameQuery = _client
          .from('profiles')
          .select(_profileColumns)
          .ilike('full_name', '%$query%');

      if (excludeUserId != null && excludeUserId.isNotEmpty) {
        usernameQuery = usernameQuery.neq('id', excludeUserId);
        nameQuery = nameQuery.neq('id', excludeUserId);
      }

      final usernameRows = await usernameQuery.order('username').limit(25);
      final nameRows = await nameQuery.order('username').limit(25);

      final profilesById = <String, GCProfile>{};
      for (final row in [...usernameRows, ...nameRows]) {
        final profile = GCProfile.fromMap(row);
        profilesById[profile.id] = profile;
      }

      final results = profilesById.values.toList()
        ..sort((a, b) => a.username.compareTo(b.username));
      return results.take(25).toList(growable: false);
    });
  }

  /// Fetches one public profile by its unique, lower-case username.
  static Future<GCProfile?> fetchPublicProfile(String rawUsername) {
    final username = GCValidators.normalizeUsername(rawUsername);
    return _guard(() async {
      final row = await _client
          .from('profiles')
          .select(_profileColumns)
          .eq('username', username)
          .maybeSingle();
      return row == null ? null : GCProfile.fromMap(row);
    });
  }

  // -------------------------------------------------------------- errors ----

  static Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on GCException {
      rethrow;
    } catch (error, stackTrace) {
      final translated = _translate(error);
      if (translated.kind == GCErrorKind.generic) {
        debugPrint('GC backend error: $error\n$stackTrace');
      }
      Error.throwWithStackTrace(translated, stackTrace);
    }
  }

  static GCException _translate(Object error) {
    if (error is AuthException) return _translateAuth(error);
    if (error is PostgrestException) return _translatePostgrest(error);
    if (_looksOffline(error)) return _offline(error);
    return GCException(
      GCErrorKind.generic,
      'Something unexpected went wrong. Please try again. (${error.runtimeType})',
      cause: error,
    );
  }

  static GCException _offline(Object error) => GCException(
        GCErrorKind.network,
        'GC can’t reach the server. Check your internet connection and try again.',
        cause: error,
      );

  static bool _looksOffline(Object error) {
    if (error is TimeoutException) return true;
    final text = error.toString().toLowerCase();
    return text.contains('socketexception') ||
        text.contains('failed host lookup') ||
        text.contains('clientexception') ||
        text.contains('connection refused') ||
        text.contains('connection closed') ||
        text.contains('connection reset') ||
        text.contains('network is unreachable') ||
        text.contains('handshakeexception');
  }

  static GCException _translateAuth(AuthException error) {
    final code = (error.code ?? '').toLowerCase();
    final text = error.message.toLowerCase();

    GCException make(GCErrorKind kind, String message) =>
        GCException(kind, message, cause: error);

    if (error is AuthRetryableFetchException || _looksOffline(error.message)) {
      return _offline(error);
    }
    if (code == 'invalid_credentials' ||
        text.contains('invalid login credentials')) {
      return make(
        GCErrorKind.invalidCredentials,
        'Incorrect email or password. Check them and try again.',
      );
    }
    if (code == 'email_not_confirmed' || text.contains('email not confirmed')) {
      return make(
        GCErrorKind.emailNotConfirmed,
        'Your email isn’t confirmed yet. Open the confirmation link we sent '
        'you, or request a new one.',
      );
    }
    if (code == 'user_already_exists' ||
        code == 'email_exists' ||
        text.contains('already registered') ||
        text.contains('already been registered')) {
      return make(
        GCErrorKind.emailExists,
        'An account with this email already exists. Try signing in instead.',
      );
    }
    if (error is AuthWeakPasswordException || code == 'weak_password') {
      return make(
        GCErrorKind.weakPassword,
        'That password is too weak. Use a longer one that mixes letters, '
        'numbers and symbols.',
      );
    }
    if (code.contains('rate_limit') || error.statusCode == '429') {
      return make(
        GCErrorKind.rateLimited,
        'Too many attempts. Please wait a minute and try again.',
      );
    }
    if (code == 'signup_disabled' || text.contains('signups not allowed')) {
      return make(
        GCErrorKind.signUpDisabled,
        'New sign-ups are turned off for this GC project right now.',
      );
    }
    if (code == 'email_provider_disabled') {
      return make(
        GCErrorKind.setupMissing,
        'Email and password sign-in is turned off in Supabase. Enable the '
        'Email provider under Authentication → Providers.',
      );
    }
    if (code == 'email_address_invalid') {
      return make(
        GCErrorKind.generic,
        'That email address wasn’t accepted. Check it for typos.',
      );
    }
    if (error is AuthSessionMissingException ||
        code == 'session_expired' ||
        code == 'session_not_found' ||
        code == 'refresh_token_not_found' ||
        code == 'bad_jwt') {
      return make(
        GCErrorKind.notSignedIn,
        'Your session has expired. Please sign in again.',
      );
    }
    return make(
      GCErrorKind.generic,
      error.message.isEmpty ? 'Authentication failed. Please try again.' : error.message,
    );
  }

  static GCException _translatePostgrest(PostgrestException error) {
    final code = error.code ?? '';
    final text = error.message.toLowerCase();

    GCException make(GCErrorKind kind, String message) =>
        GCException(kind, message, cause: error);

    if (code == '23505') {
      // Unique violation: either the primary key (profile already exists) or
      // the username. The constraint names come from gc_profiles.sql.
      if (text.contains('pkey')) {
        return make(GCErrorKind.profileExists, 'You already have a GC profile.');
      }
      return make(
        GCErrorKind.usernameTaken,
        'That username is already taken. Try another one.',
      );
    }
    if (code == '23514') {
      if (text.contains('username')) {
        return make(
          GCErrorKind.generic,
          'Usernames need 3–24 characters: lowercase letters, numbers, dots or underscores.',
        );
      }
      if (text.contains('full_name')) {
        return make(GCErrorKind.generic, 'Display names must be 1–40 characters.');
      }
      if (text.contains('bio')) {
        return make(GCErrorKind.generic, 'Your bio can be at most 120 characters.');
      }
      return make(GCErrorKind.generic, 'One of the profile values isn’t allowed.');
    }
    if (code == '42P01' ||
        code == 'PGRST205' ||
        text.contains('could not find the table')) {
      return make(
        GCErrorKind.setupMissing,
        'GC’s profiles table wasn’t found in Supabase. Run gc_profiles.sql in '
        'the Supabase SQL Editor, then try again.',
      );
    }
    if (code == '42703' || code == 'PGRST204') {
      return make(
        GCErrorKind.setupMissing,
        'The profiles table in Supabase doesn’t match gc_profiles.sql (a column '
        'is missing). Review it in the SQL Editor.',
      );
    }
    if (code == '42501') {
      return make(
        GCErrorKind.setupMissing,
        'Supabase denied this request. Check that gc_profiles.sql ran completely '
        '(policies and grants).',
      );
    }
    if (code == 'PGRST301' || code == 'PGRST303' || text.contains('jwt')) {
      return make(
        GCErrorKind.notSignedIn,
        'Your session has expired. Please sign in again.',
      );
    }
    if (_looksOffline(error.message)) return _offline(error);
    return make(
      GCErrorKind.generic,
      'The database returned an error: ${error.message}',
    );
  }
}
