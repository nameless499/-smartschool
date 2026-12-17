import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:smartschool/models/document_type.dart';
import 'package:smartschool/services/document_stamp.dart';

DocumentType doc(String name) => DocumentType.fromJson({
  'id': name,
  'name': name,
  'base_price': 80,
  'additional_copy_price': 80,
});

void main() {
  test('check codes are 10 symbols that are hard to misread', () {
    final r = Random(1);
    final codes = {for (var i = 0; i < 1000; i++) DocumentStamp.newCode(r)};
    expect(codes.length, 1000);
    for (final c in codes) {
      expect(c, matches(RegExp(r'^[23456789ABCDEFGHJKMNPQRSTWXYZ]{10}$')));
    }
  });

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

  test('the strip goes below the page, which is left as it was', () {
    final page = img.Image(width: 1600, height: 2000);
    img.fill(page, color: img.ColorRgb8(200, 30, 30));
    final out = img.decodeJpg(
      DocumentStamp.stamp(
        Uint8List.fromList(img.encodePng(page)),
        code: '7KQ2M9XD4P',
        requestNumber: 'REQ-202612-00012',
      ),
    )!;
    expect(out.width, 1600);
    expect(out.height, greaterThan(2000));
    // The page is untouched (JPEG is close, not exact).
    final p = out.getPixel(800, 1000);
    expect(p.r, greaterThan(170));
    expect(p.g, lessThan(70));
    // The strip has dark marks (the QR code) on white.
    var dark = 0;
    for (var y = 2010; y < out.height; y += 2) {
      for (var x = 0; x < 300; x += 2) {
        if (out.getPixel(x, y).r < 80) dark++;
      }
    }
    expect(dark, greaterThan(500));
  });

  test('a file that is not an image is refused', () {
    expect(
      () => DocumentStamp.stamp(
        Uint8List.fromList([1, 2, 3]),
        code: '7KQ2M9XD4P',
        requestNumber: 'REQ',
      ),
      throwsFormatException,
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
