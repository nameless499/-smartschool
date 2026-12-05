import 'dart:io';

import 'package:flutter/foundation.dart';

import 'ocr_service.dart';
import 'ocr_service_mobile.dart';
import 'ocr_service_web.dart';

class OCRServiceFactory {
  static OCRService create() {
    if (kIsWeb) {
      return WebOCRService();
    }

    if (Platform.isAndroid || Platform.isIOS) {
      return MobileOCRService();
    }

    return WebOCRService();
  }
}
