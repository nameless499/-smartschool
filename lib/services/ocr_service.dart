import 'dart:io';
import 'dart:ui' show Rect;

class OCRTextRegion {
  final String text;
  final Rect boundingBox;

  const OCRTextRegion({required this.text, required this.boundingBox});
}

class OCRResult {
  final String fullText;
  final List<OCRTextRegion> regions;

  const OCRResult({required this.fullText, required this.regions});
}

abstract class OCRService {
  Future<String> extractText(File imageFile);

  Future<OCRResult> extractTextResult(File imageFile);

  void dispose();
}
