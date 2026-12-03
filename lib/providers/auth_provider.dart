import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/auth_service.dart';
import '../models/profile_model.dart';

class AuthProvider extends ChangeNotifier {
  final AuthService _authService = AuthService();

  Session? _session;
  ProfileModel? _profile;

  bool _isLoading = false;
  String? _error;

  bool _isVerified = false;
  bool _staffVerified = false;

  String? _staffPosition;
  Map<String, dynamic>? _verifiedStudent;

  Session? get session => _session;
  ProfileModel? get profile => _profile;

  bool get isLoading => _isLoading;
  String? get error => _error;

  bool get isAuthenticated => _session != null;
  String? get role => _profile?.role;

  bool get isVerified => _isVerified;
  bool get isStaffVerified => _staffVerified;

  String? get staffPosition => _staffPosition;

  Map<String, dynamic>? get verifiedStudent => _verifiedStudent;

  String? get verifiedStudentId => _verifiedStudent?['student_id'] as String?;

  AuthProvider() {
    _init();
  }

  String _friendlyError(Object error) {
    if (error is AuthException) {
      final message = error.message.toLowerCase();

      if (message.contains('invalid login credentials')) {
        return 'Incorrect email or password.';
      }

      if (message.contains('email not confirmed')) {
        return 'Please verify your email before logging in.';
      }

      if (message.contains('network') || message.contains('connection')) {
        return 'Connection problem. Please check your internet.';
      }

      return 'Authentication failed. Please try again.';
    }

    final message = error.toString().replaceFirst('Exception: ', '');

    if (message.contains('SocketException') ||
        message.toLowerCase().contains('network')) {
      return 'Connection problem. Please check your internet.';
    }

    return message;
  }

  void _clearVerification() {
    _isVerified = false;
    _staffVerified = false;
    _staffPosition = null;
    _verifiedStudent = null;
  }

  Future<void> _init() async {
    _session = _authService.currentSession;

    if (_session != null) {
      await loadProfile();
    } else {
      _profile = null;
    }

    _clearVerification();
    notifyListeners();
  }

  Future<void> loadProfile() async {
    if (_session == null) return;

    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      _profile = await _authService.getCurrentProfile();
    } catch (e) {
      _profile = null;
      _error = _friendlyError(e);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> refreshProfile() async {
    await loadProfile();
  }

  // PROFILE AVATAR

  Future<void> uploadAvatar(Uint8List bytes, String extension) async {
    if (_session == null) {
      _error = 'Please log in first.';
      notifyListeners();
      return;
    }

    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      await _authService.updateAvatar(bytes, extension);
      await loadProfile();
    } catch (e) {
      _error = _friendlyError(e);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // STAFF VERIFICATION

  Future<bool> verifyStaff(String employeeId) async {
    if (_profile == null) {
      _error = 'No profile found. Please log in again.';
      notifyListeners();
      return false;
    }

    if (employeeId.trim().isEmpty) {
      _error = 'Please enter your employee ID.';
      notifyListeners();
      return false;
    }

    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final userRole = _profile!.role;

      if (userRole != 'registrar' && userRole != 'admin') {
        throw Exception('This account is not authorized as staff.');
      }

      final response = await Supabase.instance.client.rpc(
        'verify_staff',
        params: {
          'p_employee_id': employeeId.trim().toUpperCase(),
          'p_role': userRole,
        },
      );

      if (response is! List || response.isEmpty) {
        throw Exception('Employee ID not found.');
      }

      final first = response.first;

      if (first is! Map) {
        throw Exception('Invalid staff verification response.');
      }

      final staff = Map<String, dynamic>.from(first);

      final staffEmail = staff['email']?.toString().trim().toLowerCase();

      final myEmail = _profile!.email.trim().toLowerCase();

      if (staffEmail == null || staffEmail.isEmpty) {
        throw Exception('Staff record has no registered email.');
      }

      if (staffEmail != myEmail) {
        throw Exception('Employee ID does not match your account email.');
      }

      _staffPosition = staff['job_position']?.toString();
      _staffVerified = true;

      return true;
    } catch (e) {
      _staffVerified = false;
      _staffPosition = null;
      _error = _friendlyError(e);
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // STUDENT VERIFICATION

  Future<bool> verifyStudentId(String studentId) async {
    if (_profile == null) {
      _error = 'No profile found. Please log in again.';
      notifyListeners();
      return false;
    }

    if (studentId.trim().isEmpty) {
      _error = 'Please enter your student ID.';
      notifyListeners();
      return false;
    }

    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final response = await Supabase.instance.client.rpc(
        'verify_student_id',
        params: {'p_student_id': studentId.trim()},
      );

      if (response is! List || response.isEmpty) {
        throw Exception('Student ID not found in Medina College records.');
      }

      final first = response.first;

      if (first is! Map) {
        throw Exception('Invalid student verification response.');
      }

      final student = Map<String, dynamic>.from(first);

      final enteredName = _profile!.fullName.trim().toLowerCase();

      final recordName =
          student['full_name']?.toString().trim().toLowerCase() ?? '';

      if (recordName.isEmpty) {
        throw Exception('Student record has no registered name.');
      }

      final enteredParts = enteredName.split(RegExp(r'\s+'));
      final recordParts = recordName.split(RegExp(r'\s+'));

      final enteredFirst = enteredParts.first;
      final enteredLast = enteredParts.length > 1 ? enteredParts.last : '';

      final recordFirst = recordParts.first;
      final recordLast = recordParts.length > 1 ? recordParts.last : '';

      if (enteredFirst != recordFirst || enteredLast != recordLast) {
        throw Exception(
          'Student ID was found, but the name does not match '
          'your profile. Please contact the Registrar for assistance.',
        );
      }

      _verifiedStudent = student;
      _isVerified = true;

      return true;
    } catch (e) {
      _verifiedStudent = null;
      _isVerified = false;
      _error = _friendlyError(e);
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // STUDENT REGISTRATION

  Future<void> signUp({
    required String studentId,
    required String email,
    required String password,
    required String fullName,
    String role = 'student',
  }) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      _session = await _authService.signUp(
        studentId: studentId,
        email: email,
        password: password,
        fullName: fullName,
        role: role,
      );

      _profile = null;
      _clearVerification();

      // A null session can mean email confirmation is required.
      // Registration may still have succeeded.
      if (_session == null) {
        return;
      }

      await loadProfile();

      if (_profile == null && _error == null) {
        _error =
            'Your account was created, but your profile could not be loaded.';
      }
    } catch (e) {
      _error = _friendlyError(e);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // LOGIN

  Future<void> signIn({
    required String identifier,
    required String password,
  }) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      _profile = null;
      _clearVerification();

      _session = await _authService.signIn(
        identifier: identifier,
        password: password,
      );

      await loadProfile();

      if (_profile == null && _error == null) {
        _error =
            'Login succeeded, but your account profile could not be loaded. '
            'Please contact the administrator.';
      }
    } catch (e) {
      _session = null;
      _profile = null;
      _clearVerification();
      _error = _friendlyError(e);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // LOGOUT

  Future<void> signOut() async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      await _authService.signOut();

      _session = null;
      _profile = null;
      _clearVerification();
    } catch (e) {
      _error = _friendlyError(e);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // PASSWORD RESET

  Future<void> resetPassword(String identifier) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      await _authService.resetPassword(identifier);
    } catch (e) {
      _error = _friendlyError(e);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
}
