import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/constants.dart';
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

  // From get_my_student_status(): category, enrollment status, standing.
  Map<String, dynamic>? _studentStatus;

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

  Map<String, dynamic>? get studentStatus => _studentStatus;

  /// 'Student', 'Inactive', 'Alumni' or 'Former' (null when no student
  /// record is
  /// linked).
  String? get studentCategory =>
      _studentStatus?['student_category']?.toString();

  bool get isAlumni => studentCategory == 'Alumni';

  /// The student's username (alr20230418), or null for staff and for
  /// accounts made by the old sign-up, which log in with a Gmail.
  String? get username => AppConstants.usernameFromLoginEmail(_profile?.email);

  /// True until the student replaces the temporary password from the
  /// Registrar's email.
  bool get usesTemporaryPassword =>
      Supabase.instance.client.auth.currentUser?.appMetadata['temp_password'] ==
      true;

  /// Called after the password is changed, so the reminder goes away.
  /// Changing the password signs in again with a new session.
  void passwordChanged() {
    _session = _authService.currentSession ?? _session;
    notifyListeners();
  }

  bool get isFormerStudent => studentCategory == 'Former';

  /// Was enrolled, but no enrollment form for this term yet.
  bool get isInactive => studentCategory == 'Inactive';

  /// 'Enrolled', 'Not Enrolled', 'Graduated', 'Transferred Out' or
  /// 'Dropped'.
  String? get enrollmentStatus =>
      _studentStatus?['enrollment_status']?.toString();

  AuthProvider() {
    _init();
  }

  String _friendlyError(Object error) {
    if (error is AuthException) {
      final message = error.message.toLowerCase();

      if (message.contains('invalid login credentials')) {
        return 'Incorrect username or password.';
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
    _studentStatus = null;
  }

  Future<void> _init() async {
    _session = _authService.currentSession;

    // Clear first: loadProfile() restores verification for students.
    _clearVerification();

    if (_session != null) {
      await loadProfile();
    } else {
      _profile = null;
    }

    notifyListeners();
  }

  Future<void> loadProfile() async {
    if (_session == null) return;

    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      _profile = await _authService.getCurrentProfile();
      await _restoreStudentVerification();
    } catch (e) {
      _profile = null;
      _error = _friendlyError(e);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Students who registered through the auto-approved flow already had
  // their details matched on the server, and their profile is linked to
  // the record. Load that record instead of asking for the Student ID on
  // every login. Profiles without a linked Student ID still go through
  // the manual verification screen.
  Future<void> _restoreStudentVerification() async {
    final profile = _profile;
    final studentId = profile?.studentId?.trim() ?? '';

    if (profile == null || profile.role != 'student' || studentId.isEmpty) {
      return;
    }

    try {
      final response = await Supabase.instance.client.rpc(
        'verify_student_id',
        params: {'p_student_id': studentId},
      );

      if (response is List && response.isNotEmpty && response.first is Map) {
        _verifiedStudent = Map<String, dynamic>.from(response.first as Map);
        _isVerified = true;
      }
    } catch (e) {
      // Fall back to the manual verification screen.
      debugPrint('AUTO STUDENT VERIFICATION FAILED: $e');
    }

    await refreshStudentStatus(notify: false);
  }

  /// Reloads whether the signed-in student is a current student or alumni.
  Future<void> refreshStudentStatus({bool notify = true}) async {
    if (_profile?.role != 'student') return;

    try {
      final response = await Supabase.instance.client.rpc(
        'get_my_student_status',
      );

      _studentStatus = response is Map
          ? Map<String, dynamic>.from(response)
          : null;
    } catch (e) {
      debugPrint('STUDENT STATUS LOAD FAILED: $e');
      _studentStatus = null;
    }

    if (notify) notifyListeners();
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

      await refreshStudentStatus(notify: false);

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

      // A temporary password stops working after 7 days.
      final meta = _session!.user.appMetadata;
      final expires = DateTime.tryParse(
        meta['temp_expires_at']?.toString() ?? '',
      );
      if (meta['temp_password'] == true &&
          expires != null &&
          DateTime.now().isAfter(expires)) {
        await _authService.signOut();
        throw Exception(
          "Your temporary password has expired. Ask the Registrar's Office "
          'to send your login details again.',
        );
      }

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
