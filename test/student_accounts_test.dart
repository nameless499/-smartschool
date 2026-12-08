import 'package:flutter_test/flutter_test.dart';
import 'package:smartschool/config/constants.dart';
import 'package:smartschool/models/document_type.dart';
import 'package:smartschool/services/student_account_service.dart';
import 'package:smartschool/utils/student_types.dart';

DocumentType _doc(String availableTo) => DocumentType(
  id: 'd',
  name: 'Doc',
  category: 'Academic',
  basePrice: 100,
  additionalCopyPrice: 50,
  isActive: true,
  availableTo: availableTo,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  group('username login', () {
    test('a username maps to the internal login email and back', () {
      final email = AppConstants.studentLoginEmail(' ALR20230418 ');
      expect(email, 'alr20230418@${AppConstants.studentLoginDomain}');
      expect(AppConstants.usernameFromLoginEmail(email), 'alr20230418');
    });

    test('staff and old Gmail logins have no username', () {
      expect(AppConstants.usernameFromLoginEmail('ana@gmail.com'), isNull);
      expect(AppConstants.usernameFromLoginEmail(null), isNull);
    });

    test('usernames are lower-case letters and digits', () {
      expect(AppConstants.usernamePattern.hasMatch('alr20230418'), isTrue);
      expect(AppConstants.usernamePattern.hasMatch('jo202304521'), isTrue);
      expect(AppConstants.usernamePattern.hasMatch('alr-2023'), isFalse);
      expect(AppConstants.usernamePattern.hasMatch('ana@gmail.com'), isFalse);
    });
  });

  group('student accounts page', () {
    StudentAccount account(String state, {String? email}) =>
        StudentAccount.fromJson({
          'id': 'x',
          'student_id': '23-0418',
          'full_name': 'Ana Lim Reyes',
          'student_category': 'Student',
          'username': 'alr20230418',
          'personal_email': email,
          'account_state': state,
        });

    test('logged-in students cannot be selected for sending', () {
      expect(account('active').canSelect, isFalse);
      expect(account('sent').canSelect, isTrue);
      expect(account('not').canSelect, isTrue);
    });

    test('a student with no email on record has no email', () {
      expect(account('not').hasEmail, isFalse);
      expect(account('not', email: 'ana@yahoo.com').hasEmail, isTrue);
    });
  });

  group('inactive students', () {
    test('get the documents offered to former students', () {
      expect(_doc('Student,Inactive,Former').isAvailableFor('Inactive'), isTrue);
      expect(_doc('Student').isAvailableFor('Inactive'), isFalse);
      expect(_doc('Alumni').isAvailableFor('Inactive'), isFalse);
      expect(_doc('All').isAvailableFor('Inactive'), isTrue);
    });

    test('are labelled and explained', () {
      expect(StudentTypes.label('Inactive'), 'Inactive');
      expect(StudentTypes.label('Student'), 'Current');
      expect(StudentTypes.reason('Inactive'), contains('no enrollment form'));
      expect(
        _doc('Student,Inactive,Former').audienceLabel,
        'Current students & Inactive students & Former students',
      );
    });
  });

  test('extra copies cost the extra-copy price', () {
    expect(_doc('All').priceFor(1), 100);
    expect(_doc('All').priceFor(3), 200);
  });
}
