import 'dart:io';

import 'ocr_service.dart';

class WebOCRService implements OCRService {
  @override
  Future<String> extractText(File imageFile) async {
    final result = await extractTextResult(imageFile);
    return result.fullText;
  }

  @override
  Future<OCRResult> extractTextResult(File imageFile) async {
    throw UnsupportedError(
      'Handwriting OCR is currently available only on Android and iOS. '
      'Please use the mobile app to scan enrollment forms.',
    );
  }

  @override
  void dispose() {
    // No resources to release.
  }
}
