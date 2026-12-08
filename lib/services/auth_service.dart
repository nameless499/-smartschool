import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/constants.dart';
import '../models/profile_model.dart';

class AuthService {
  final SupabaseClient _client = Supabase.instance.client;

  Session? get currentSession => _client.auth.currentSession;

  User? get currentUser => _client.auth.currentUser;

  String _normalizeEmail(String email) {
    final normalized = email.trim().toLowerCase();

    if (normalized.isEmpty || !normalized.contains('@')) {
      throw Exception('Please enter your registered email address.');
    }

    return normalized;
  }

  /// Students type their username; staff (and accounts made by the old
  /// sign-up) type their email.
  String loginEmailFor(String identifier) {
    final value = identifier.trim().toLowerCase();

    if (value.contains('@')) return _normalizeEmail(value);

    if (!AppConstants.usernamePattern.hasMatch(value)) {
      throw Exception(
        'Enter your username (for example alr20230418) or staff email.',
      );
    }

    return AppConstants.studentLoginEmail(value);
  }

  String _authErrorMessage(AuthException e) {
    final message = e.message.toLowerCase();

    if (message.contains('invalid login credentials')) {
      return 'Incorrect username or password.';
    }

    if (message.contains('email not confirmed')) {
      return 'Please verify your email before logging in.';
    }

    if (message.contains('already registered') ||
        message.contains('already exists')) {
      return 'This email is already registered.';
    }

    if (message.contains('password')) {
      return 'Your password does not meet the required conditions.';
    }

    if (message.contains('rate limit')) {
      return 'Too many attempts. Please wait before trying again.';
    }

    return 'Authentication failed. Please try again.';
  }

  Future<Session> signIn({
    required String identifier,
    required String password,
  }) async {
    if (identifier.trim().isEmpty) {
      throw Exception('Please enter your username or email.');
    }

    if (password.isEmpty) {
      throw Exception('Please enter your password.');
    }

    final email = loginEmailFor(identifier);

    try {
      final response = await _client.auth.signInWithPassword(
        email: email,
        password: password,
      );

      final session = response.session;

      if (session == null) {
        throw Exception('Login could not be completed.');
      }

      return session;
    } on AuthException catch (e) {
      throw Exception(_authErrorMessage(e));
    }
  }

  Future<void> signOut() async {
    try {
      await _client.auth.signOut();
    } on AuthException catch (e) {
      throw Exception(_authErrorMessage(e));
    }
  }

  Future<void> resetPassword(String email) async {
    final normalizedEmail = _normalizeEmail(email);

    try {
      await _client.auth.resetPasswordForEmail(
        normalizedEmail,
        redirectTo: 'io.supabase.smartschool://reset-password',
      );
    } on AuthException catch (e) {
      throw Exception(_authErrorMessage(e));
    }
  }

  Future<ProfileModel> getCurrentProfile() async {
    final user = currentUser;

    if (user == null) {
      throw Exception('No authenticated user found.');
    }

    try {
      final response = await _client
          .from('profiles')
          .select()
          .eq('id', user.id)
          .maybeSingle();

      if (response == null) {
        throw Exception(
          'Your account profile could not be found. '
          'Please contact the administrator.',
        );
      }

      return ProfileModel.fromJson(response);
    } on PostgrestException {
      throw Exception(
        'Unable to retrieve your account profile. Please try again.',
      );
    }
  }

  Future<void> updateAvatar(Uint8List bytes, String extension) async {
    final user = currentUser;

    if (user == null) {
      throw Exception('Please log in before updating your profile picture.');
    }

    if (bytes.isEmpty) {
      throw Exception('The selected image is empty.');
    }

    final safeExtension = extension.trim().toLowerCase().replaceAll('.', '');

    const allowedExtensions = ['jpg', 'jpeg', 'png', 'webp'];

    if (!allowedExtensions.contains(safeExtension)) {
      throw Exception('Unsupported image format.');
    }

    final path = '${user.id}/avatar.$safeExtension';

    try {
      await _client.storage
          .from('avatars')
          .uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(
              upsert: true,
              contentType: safeExtension == 'png'
                  ? 'image/png'
                  : safeExtension == 'webp'
                  ? 'image/webp'
                  : 'image/jpeg',
            ),
          );

      final publicUrl = _client.storage.from('avatars').getPublicUrl(path);

      final urlWithTimestamp =
          '$publicUrl?t=${DateTime.now().millisecondsSinceEpoch}';

      await _client
          .from('profiles')
          .update({
            'avatar_url': urlWithTimestamp,
            'updated_at': DateTime.now().toIso8601String(),
          })
          .eq('id', user.id);
    } on StorageException {
      throw Exception(
        'Unable to upload your profile picture. Please try again.',
      );
    } on PostgrestException {
      throw Exception(
        'Your picture was uploaded, but your profile could not be updated.',
      );
    }
  }
}
