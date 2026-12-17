/// The check code on every released e-copy. The server adds it (a QR code
/// and the code in the bottom-right corner of each page, see the
/// release-document function); the Verify a document page reads it.
///
/// It has no Flutter or database code, so it can be tested on its own.
class DocumentStamp {
  /// The public website. Its "Verify a document" page checks a code.
  static const siteHost = 'medinasmartschool.com';

  /// What the QR code opens. The web app uses # links, so this works on
  /// any static host.
  static String verifyUrl(String code) => 'https://$siteHost/#/verify/$code';

  static const codeLength = 10;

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
}
