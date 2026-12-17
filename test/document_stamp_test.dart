import 'package:flutter_test/flutter_test.dart';
import 'package:smartschool/models/document_type.dart';
import 'package:smartschool/services/document_stamp.dart';

DocumentType doc(String name) => DocumentType.fromJson({
  'id': name,
  'name': name,
  'base_price': 80,
  'additional_copy_price': 80,
});

void main() {
  test('a typed, dashed or linked code reads the same', () {
    expect(DocumentStamp.display('7KQ2M9XD4P'), '7KQ2M-9XD4P');
    expect(DocumentStamp.normalize(' 7kq2m-9xd4p '), '7KQ2M9XD4P');
    expect(
      DocumentStamp.normalize(DocumentStamp.verifyUrl('7KQ2M9XD4P')),
      '7KQ2M9XD4P',
    );
    expect(
      DocumentStamp.verifyUrl('7KQ2M9XD4P'),
      'https://medinasmartschool.com/#/verify/7KQ2M9XD4P',
    );
  });

  test('documents come in two groups, Transcript of Records first', () {
    final groups = DocumentType.grouped([
      doc('Certification - Good Moral'),
      doc('Transcript of Records - Employment'),
      doc('Certificate of Enrollment'),
    ]);
    expect(groups.map((g) => g.key), ['Transcript of Records', 'Other Certificates']);
    expect(groups.last.value.map((t) => t.name), [
      'Certificate of Enrollment',
      'Certification - Good Moral',
    ]);
    // No TOR (e.g. a current student): only one group.
    expect(
      DocumentType.grouped([doc('Certificate of Enrollment')]).map((g) => g.key),
      ['Other Certificates'],
    );
  });
}
