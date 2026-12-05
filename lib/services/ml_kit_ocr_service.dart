import 'dart:async';
import 'dart:io';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'ocr_service.dart';

class MLKitOCRService implements OCRService {
  final TextRecognizer _textRecognizer;

  bool _isDisposed = false;

  MLKitOCRService({TextRecognitionScript script = TextRecognitionScript.latin})
    : _textRecognizer = TextRecognizer(script: script);

  /// Extracts all recognized text from an image.
  @override
  Future<String> extractText(File imageFile) async {
    final result = await extractTextResult(imageFile);
    return result.fullText;
  }

  /// Extracts text together with its bounding-box positions.
  @override
  Future<OCRResult> extractTextResult(File imageFile) async {
    if (_isDisposed) {
      throw StateError('OCRService has already been disposed.');
    }

    if (!await imageFile.exists()) {
      throw Exception('The selected image file does not exist.');
    }

    if (await imageFile.length() == 0) {
      throw Exception('The selected image file is empty.');
    }

    try {
      final inputImage = InputImage.fromFilePath(imageFile.path);

      final recognizedText = await _textRecognizer.processImage(inputImage);

      final List<OCRTextRegion> regions = [];

      // Extract individual text lines and their positions.
      for (final block in recognizedText.blocks) {
        for (final line in block.lines) {
          final text = line.text.trim();

          if (text.isEmpty) continue;

          regions.add(OCRTextRegion(text: text, boundingBox: line.boundingBox));
        }
      }

      return OCRResult(fullText: recognizedText.text, regions: regions);
    } catch (e) {
      throw Exception('Failed to recognize text from image: $e');
    }
  }

  /// Releases the Google ML Kit text recognizer.
  @override
  void dispose() {
    if (_isDisposed) return;

    _isDisposed = true;
    unawaited(_textRecognizer.close());
  }
}
