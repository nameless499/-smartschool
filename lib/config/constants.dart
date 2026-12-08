class AppConstants {
  static const String appName = 'SmartSchool';
  static const String appVersion = '1.0.0';

  // Supabase buckets
  static const String studentDocumentsBucket = 'student_documents';
  static const String requirementsBucket = 'requirements';
  static const String releasedDocumentsBucket = 'released_documents';
  static const String paymentReceiptsBucket = 'payment_receipts';

  // Roles
  static const String roleStudent = 'student';
  static const String roleRegistrar = 'registrar';
  static const String roleAdmin = 'admin';

  /// Students log in with a username (initials + Student ID, e.g.
  /// alr20230418). Behind the scenes the login is username@this domain;
  /// no mail is ever sent there. Must match LOGIN_DOMAIN in
  /// supabase/functions/student-accounts/index.ts.
  static const String studentLoginDomain = 'students.medinacollege.edu.ph';

  /// The internal login email for a student [username].
  static String studentLoginEmail(String username) =>
      '${username.trim().toLowerCase()}@$studentLoginDomain';

  /// The username in a student login email, or null for other emails.
  static String? usernameFromLoginEmail(String? email) {
    final value = email?.trim().toLowerCase() ?? '';
    const suffix = '@$studentLoginDomain';
    return value.endsWith(suffix)
        ? value.substring(0, value.length - suffix.length)
        : null;
  }

  /// Usernames are lower-case letters and digits only.
  static final RegExp usernamePattern = RegExp(r'^[a-z0-9]{3,40}$');
}
