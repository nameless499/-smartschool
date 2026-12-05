import 'dart:io';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'ocr_service.dart';

class MobileOCRService implements OCRService {
  final TextRecognizer _textRecognizer = TextRecognizer();

  @override
  Future<String> extractText(File imageFile) async {
    final result = await extractTextResult(imageFile);
    return result.fullText;
  }

  @override
  Future<OCRResult> extractTextResult(File imageFile) async {
    try {
      if (!await imageFile.exists()) {
        throw Exception('The scanned image does not exist.');
      }

      final inputImage = InputImage.fromFile(imageFile);

      final RecognizedText recognizedText = await _textRecognizer.processImage(
        inputImage,
      );

      final regions = <OCRTextRegion>[];

      for (final block in recognizedText.blocks) {
        for (final line in block.lines) {
          final text = line.text.trim();

          if (text.isEmpty) continue;

          regions.add(OCRTextRegion(text: text, boundingBox: line.boundingBox));
        }
      }

      return OCRResult(fullText: recognizedText.text, regions: regions);
    } catch (e) {
      throw Exception('OCR failed: $e');
    }
  }

  @override
  void dispose() {
    _textRecognizer.close();
  }
}
