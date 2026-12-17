import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:qr/qr.dart';

/// The check strip added to the bottom of every released e-copy: a QR code
/// and a check code that open the original kept in SmartSchool, so anyone
/// holding a printout can see whether it was changed.
///
/// It has no Flutter or database code, so it can be tested on its own.
class DocumentStamp {
  /// The public website. Its "Verify a document" page checks a code.
  static const siteHost = 'medinasmartschool.com';

  /// What the QR code opens. The web app uses # links, so this works on
  /// any static host.
  static String verifyUrl(String code) => 'https://$siteHost/#/verify/$code';

  /// Letters and digits that can't be mistaken for one another (no 0/O,
  /// 1/I/L, U/V pairs): 29 symbols.
  static const _alphabet = '23456789ABCDEFGHJKMNPQRSTWXYZ';
  static const codeLength = 10;

  /// A new random check code: 10 symbols, about 48 bits, too many to guess.
  static String newCode([Random? random]) {
    final r = random ?? Random.secure();
    return List.generate(
      codeLength,
      (_) => _alphabet[r.nextInt(_alphabet.length)],
    ).join();
  }

  /// "7KQ2M9XD4P" -> "7KQ2M-9XD4P", easier to read and type.
  static String display(String code) => code.length == codeLength
      ? '${code.substring(0, 5)}-${code.substring(5)}'
      : code;

  /// What a person typed or scanned, as a code: capitals, no spaces or
  /// dashes. A pasted verify link gives its code.
  static String normalize(String input) {
    final s = input.trim();
    final fromLink = RegExp(r'verify/([A-Za-z0-9-]+)').firstMatch(s);
    return (fromLink?.group(1) ?? s)
        .toUpperCase()
        .replaceAll(RegExp(r'[^0-9A-Z]'), '');
  }

  // The strip is laid out at this width and scaled to the image's width.
  static const _baseWidth = 1200;
  static const _baseHeight = 210;
  static const _basePad = 20;

  /// [original] (a photo of the document) with the check strip below it,
  /// as a JPEG. Throws [FormatException] if [original] isn't an image.
  static Uint8List stamp(
    Uint8List original, {
    required String code,
    required String requestNumber,
  }) {
    img.Image? decoded;
    try {
      decoded = img.decodeImage(original);
    } catch (_) {
      // The decoders throw on some broken files instead of returning null.
    }
    if (decoded == null) {
      throw const FormatException('The file is not an image.');
    }
    // Phone photos are often stored sideways with a "rotate" tag.
    final page = img.bakeOrientation(decoded);

    final w = page.width;
    final scale = w / _baseWidth;
    final stripH = (_baseHeight * scale).round();
    final pad = (_basePad * scale).round();

    final out = img.Image(width: w, height: page.height + stripH);
    img.fill(out, color: img.ColorRgb8(255, 255, 255));
    img.compositeImage(out, page, dstX: 0, dstY: 0);
    img.drawLine(
      out,
      x1: 0,
      y1: page.height,
      x2: w - 1,
      y2: page.height,
      color: img.ColorRgb8(170, 170, 170),
      thickness: max(1, (2 * scale).round()),
    );

    // The QR code, drawn at full size so it stays sharp.
    final qr = QrImage(
      QrCode.fromData(
        data: verifyUrl(code),
        errorCorrectLevel: QrErrorCorrectLevel.M,
      ),
    );
    final n = qr.moduleCount;
    final qrBox = stripH - 2 * pad;
    final cell = max(1, qrBox ~/ n);
    final qrX = pad;
    final qrY = page.height + pad + (qrBox - cell * n) ~/ 2;
    final black = img.ColorRgb8(0, 0, 0);
    for (var row = 0; row < n; row++) {
      for (var col = 0; col < n; col++) {
        if (qr.isDark(row, col)) {
          img.fillRect(
            out,
            x1: qrX + col * cell,
            y1: qrY + row * cell,
            x2: qrX + (col + 1) * cell - 1,
            y2: qrY + (row + 1) * cell - 1,
            color: black,
          );
        }
      }
    }

    // The words, laid out at the base size, then scaled to fit.
    final textX = _baseHeight; // just right of the QR code
    final text = img.Image(width: _baseWidth - textX, height: _baseHeight);
    img.fill(text, color: img.ColorRgb8(255, 255, 255));
    final green = img.ColorRgb8(0, 102, 51);
    final grey = img.ColorRgb8(60, 60, 60);
    img.drawString(text, 'VERIFY THIS DOCUMENT',
        font: img.arial24, x: 0, y: 22, color: green);
    img.drawString(text, 'Code: ${display(code)}',
        font: img.arial48, x: 0, y: 54, color: black);
    img.drawString(text, 'Ref: $requestNumber',
        font: img.arial24, x: 0, y: 112, color: grey);
    img.drawString(
        text, 'Scan the QR code, or go to $siteHost and tap',
        font: img.arial24, x: 0, y: 142, color: grey);
    img.drawString(text, '"Verify a document". Compare it with the original.',
        font: img.arial24, x: 0, y: 168, color: grey);

    final scaledText = img.copyResize(
      text,
      width: max(1, (text.width * scale).round()),
      height: stripH,
      interpolation: img.Interpolation.cubic,
    );
    img.compositeImage(
      out,
      scaledText,
      dstX: (textX * scale).round(),
      dstY: page.height,
    );

    return img.encodeJpg(out, quality: 92);
  }

  /// [fileName] with a .jpg extension, since [stamp] returns a JPEG.
  static String jpgName(String fileName) {
    final dot = fileName.lastIndexOf('.');
    return '${dot > 0 ? fileName.substring(0, dot) : fileName}.jpg';
  }
}
