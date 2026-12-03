import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/profile_model.dart';

class AuthService {
  final SupabaseClient _client = Supabase.instance.client;

  static const String _studentDomain = '@gmail.com';

  Session? get currentSession => _client.auth.currentSession;

  User? get currentUser => _client.auth.currentUser;

  // Convert student ID to the email convention used by this project.
  String _toEmail(String identifier) {
    final cleaned = identifier.trim().replaceAll(RegExp(r'\s+'), '');

    if (cleaned.isEmpty) {
      throw Exception('Please enter your email or student ID.');
    }

    if (cleaned.contains('@')) {
      return cleaned.toLowerCase();
    }

    return '$cleaned$_studentDomain';
  }

  String _authErrorMessage(AuthException e) {
    final message = e.message.toLowerCase();

    if (message.contains('invalid login credentials')) {
      return 'Incorrect email/student ID or password.';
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

  Future<Session?> signUp({
    required String studentId,
    required String email,
    required String password,
    required String fullName,
    String role = 'student',
  }) async {
    if (studentId.trim().isEmpty) {
      throw Exception('Please enter your student ID.');
    }

    if (email.trim().isEmpty) {
      throw Exception('Please enter your email address.');
    }

    if (fullName.trim().isEmpty) {
      throw Exception('Please enter your full name.');
    }

    if (password.length < 8) {
      throw Exception('Password must contain at least 8 characters.');
    }

    try {
      final response = await _client.auth.signUp(
        email: email.trim().toLowerCase(),
        password: password,
        data: {
          'full_name': fullName.trim(),
          'role': role,
          'student_id': studentId.trim(),
        },
      );

      // A null session can mean email confirmation is required.
      if (response.session == null && response.user == null) {
        throw Exception('Registration could not be completed.');
      }

      return response.session;
    } on AuthException catch (e) {
      throw Exception(_authErrorMessage(e));
    }
  }

  Future<Session> signIn({
    required String identifier,
    required String password,
  }) async {
    if (identifier.trim().isEmpty) {
      throw Exception('Please enter your email or student ID.');
    }

    if (password.isEmpty) {
      throw Exception('Please enter your password.');
    }

    final email = _toEmail(identifier);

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
    if (email.trim().isEmpty) {
      throw Exception('Please enter your email address.');
    }

    try {
      await _client.auth.resetPasswordForEmail(
        email.trim().toLowerCase(),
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
          'Your account profile could not be found. Please contact the administrator.',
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
