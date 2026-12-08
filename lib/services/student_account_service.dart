import 'package:supabase_flutter/supabase_flutter.dart';

/// One row of the Registrar's Student Accounts page.
class StudentAccount {
  StudentAccount({
    required this.id,
    required this.studentId,
    required this.fullName,
    required this.course,
    required this.yearLevel,
    required this.status,
    required this.category,
    required this.username,
    required this.email,
    required this.sentAt,
    required this.sentCount,
    required this.lastSignInAt,
    required this.loginEmail,
    required this.state,
  });

  factory StudentAccount.fromJson(Map<String, dynamic> json) => StudentAccount(
    id: json['id'] as String,
    studentId: json['student_id'] as String? ?? '',
    fullName: json['full_name'] as String? ?? '',
    course: json['course'] as String? ?? '',
    yearLevel: json['year_level'] as String? ?? '',
    status: json['status'] as String? ?? '',
    category: json['student_category'] as String? ?? 'Student',
    username: json['username'] as String?,
    email: json['personal_email'] as String?,
    sentAt: _date(json['login_sent_at']),
    sentCount: (json['login_sent_count'] as num?)?.toInt() ?? 0,
    lastSignInAt: _date(json['last_sign_in_at']),
    loginEmail: json['login_email'] as String?,
    state: AccountState.parse(json['account_state'] as String?),
  );

  static DateTime? _date(Object? value) =>
      value == null ? null : DateTime.tryParse(value.toString())?.toLocal();

  final String id;
  final String studentId;
  final String fullName;
  final String course;
  final String yearLevel;
  final String status;

  /// 'Student', 'Inactive', 'Alumni' or 'Former'.
  final String category;
  final String? username;

  /// The email on record, where login details are sent.
  final String? email;
  final DateTime? sentAt;
  final int sentCount;
  final DateTime? lastSignInAt;

  /// The login of an account made by the old sign-up (a Gmail), if any.
  final String? loginEmail;
  final AccountState state;

  bool get hasEmail => (email ?? '').isNotEmpty;

  /// Logged-in students are never sent details again: they use Forgot
  /// password.
  bool get canSelect => state != AccountState.loggedIn;
}

enum AccountState {
  notSent,
  sent,
  loggedIn;

  static AccountState parse(String? value) => switch (value) {
    'active' => loggedIn,
    'sent' => sent,
    _ => notSent,
  };
}

/// What happened to one student when login details were sent.
class SendResult {
  SendResult(this.id, this.status, this.reason);

  final String id;

  /// 'sent', 'skipped' or 'failed'.
  final String status;
  final String? reason;
}

/// Student logins: the Registrar sends usernames and temporary passwords;
/// students reset and change their passwords. The work is done by the
/// student-accounts Edge Function.
class StudentAccountService {
  final SupabaseClient _client = Supabase.instance.client;

  static const String _function = 'student-accounts';

  /// The function handles at most this many students a call.
  static const int batchSize = 10;

  Future<List<StudentAccount>> fetchAccounts() async {
    // The server returns at most 1000 rows a request.
    const pageSize = 1000;
    final accounts = <StudentAccount>[];
    for (var from = 0; ; from += pageSize) {
      final rows = await _client
          .rpc('student_account_rows')
          .range(from, from + pageSize - 1);
      for (final row in rows as List) {
        accounts.add(
          StudentAccount.fromJson(Map<String, dynamic>.from(row as Map)),
        );
      }
      if (rows.length < pageSize) break;
    }
    return accounts;
  }

  Future<Map<String, dynamic>> _call(Map<String, dynamic> body) async {
    try {
      final response = await _client.functions.invoke(_function, body: body);
      final data = response.data;
      if (data is Map) return Map<String, dynamic>.from(data);
      throw Exception('Unexpected answer from the server.');
    } on FunctionException catch (e) {
      final details = e.details;
      if (details is Map && details['message'] != null) {
        throw Exception(details['message'].toString());
      }
      throw Exception('The server could not be reached. Please try again.');
    }
  }

  Map<String, dynamic> _ok(Map<String, dynamic> data) {
    if (data['success'] != true) {
      throw Exception(data['message']?.toString() ?? 'Please try again.');
    }
    return data;
  }

  /// Sends login details to [ids] in batches, reporting progress after
  /// each batch.
  Future<List<SendResult>> sendDetails(
    List<String> ids, {
    void Function(int done, int total)? onProgress,
  }) async {
    final results = <SendResult>[];
    for (var start = 0; start < ids.length; start += batchSize) {
      final batch = ids.sublist(
        start,
        start + batchSize > ids.length ? ids.length : start + batchSize,
      );
      final data = _ok(await _call({'action': 'send', 'ids': batch}));
      for (final row in data['results'] as List) {
        final map = Map<String, dynamic>.from(row as Map);
        results.add(
          SendResult(
            map['id'] as String,
            map['status'] as String? ?? 'failed',
            map['reason'] as String?,
          ),
        );
      }
      onProgress?.call(results.length, ids.length);
    }
    return results;
  }

  /// Emails a reset code for [username]; returns the masked email it was
  /// sent to.
  Future<String> sendResetCode(String username) async {
    final data = _ok(
      await _call({
        'action': 'forgot',
        'username': username.trim().toLowerCase(),
      }),
    );
    return data['sentTo']?.toString() ?? 'your email on record';
  }

  /// Sets a new password. [current] is needed unless the session was
  /// opened with a reset code. Ends the temporary-password reminder.
  Future<void> changePassword({
    required String password,
    String? current,
  }) async {
    final email = _client.auth.currentUser?.email;
    _ok(
      await _call({
        'action': 'change_password',
        'password': password,
        if (current != null && current.isNotEmpty) 'current': current,
      }),
    );
    // A new password ends every session on the server, this one too, so
    // it cannot be refreshed. From Profile, sign straight back in with the
    // new password (this also loads temp_password: false). After a reset
    // code the screen signs out instead.
    if (current != null && current.isNotEmpty && email != null) {
      await _client.auth.signInWithPassword(email: email, password: password);
    }
  }
}
