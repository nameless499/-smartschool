import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/ocr_service.dart';
import '../../services/ocr_service_factory.dart';
import '../../routes/app_routes.dart';

class ScanPreviewScreen extends StatefulWidget {
  final XFile? imageFile;

  const ScanPreviewScreen({super.key, this.imageFile});

  @override
  State<ScanPreviewScreen> createState() => _ScanPreviewScreenState();
}

class _ScanPreviewScreenState extends State<ScanPreviewScreen> {
  bool _isProcessing = false;
  String? _errorMessage;
  String _processingMessage = 'Preparing image...';

  String _getMimeType(String path) {
    final extension = path.split('.').last.toLowerCase();

    switch (extension) {
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      default:
        throw UnsupportedError(
          'Unsupported image format. Please use JPG, PNG, or WEBP.',
        );
    }
  }

  Future<void> _extractText() async {
    if (widget.imageFile == null || _isProcessing) return;

    if (kIsWeb) {
      setState(() {
        _errorMessage =
            'OCR scanning is currently available on Android and iOS. '
            'Please use the mobile app.';
      });
      return;
    }

    setState(() {
      _isProcessing = true;
      _errorMessage = null;
      _processingMessage = 'Reading text with ML Kit...';
    });

    final OCRService ocrService = OCRServiceFactory.create();

    try {
      final File fileForOcr = File(widget.imageFile!.path);

      // STEP 1: Extract text using Google ML Kit.
      final OCRResult ocrResult = await ocrService.extractTextResult(
        fileForOcr,
      );

      final String extractedText = ocrResult.fullText;

      final List<Map<String, dynamic>> ocrRegions = ocrResult.regions.map((
        region,
      ) {
        return {
          'text': region.text,
          'left': region.boundingBox.left,
          'top': region.boundingBox.top,
          'right': region.boundingBox.right,
          'bottom': region.boundingBox.bottom,
          'width': region.boundingBox.width,
          'height': region.boundingBox.height,
        };
      }).toList();

      debugPrint('========== ML KIT OCR ==========');
      debugPrint('Text length: ${extractedText.length}');
      debugPrint('Regions: ${ocrRegions.length}');
      debugPrint('================================');

      if (!mounted) return;

      // STEP 2: Prepare the original image for Gemini.
      setState(() {
        _processingMessage = 'Analyzing enrollment form with Gemini AI...';
      });

      final imageBytes = await widget.imageFile!.readAsBytes();

      const maxImageBytes = 8 * 1024 * 1024;

      if (imageBytes.isEmpty) {
        throw Exception('The selected image is empty.');
      }

      if (imageBytes.length > maxImageBytes) {
        throw Exception(
          'Image is larger than 8 MB. Please select a smaller image.',
        );
      }

      final mimeType = _getMimeType(widget.imageFile!.path);
      final imageBase64 = base64Encode(imageBytes);

      // STEP 3: Call the Supabase Edge Function.
      final response = await Supabase.instance.client.functions.invoke(
        'enrollment-ai-scanner',
        body: {
          'imageBase64': imageBase64,
          'mimeType': mimeType,
          'extractedText': extractedText,
        },
      );

      final dynamic responseData = response.data;

      if (responseData is! Map) {
        throw Exception('Invalid response from the scanner service.');
      }

      final result = Map<String, dynamic>.from(responseData);

      if (result['success'] != true || result['fields'] is! Map) {
        throw Exception(
          result['error']?.toString() ??
              'Gemini could not extract the enrollment information.',
        );
      }

      // STEP 4: Prepare Gemini results for the review screen.
      final aiFields = Map<String, dynamic>.from(result['fields'] as Map);

      final uncertainFields = (result['uncertain_fields'] is List)
          ? (result['uncertain_fields'] as List).whereType<String>().toList()
          : <String>[];

      final aiNotes = (result['notes'] is List)
          ? (result['notes'] as List).whereType<String>().toList()
          : <String>[];

      debugPrint('========== GEMINI RESULT ==========');
      debugPrint('Extracted fields: ${aiFields.length}');
      debugPrint('Uncertain fields: ${uncertainFields.length}');
      debugPrint('Notes: ${aiNotes.length}');
      debugPrint('===================================');

      if (!mounted) return;

      // STEP 5: Open the registrar review screen.
      await context.push(
        AppRoutes.scannerExtract,
        extra: {
          'imageFile': widget.imageFile,
          'extractedText': extractedText,
          'ocrRegions': ocrRegions,
          'aiFields': aiFields,
          'uncertainFields': uncertainFields,
          'aiNotes': aiNotes,
          'aiExtractionUsed': true,
        },
      );
    } on FunctionException catch (e, stackTrace) {
      debugPrint('========== EDGE FUNCTION ERROR ==========');
      debugPrint('Status: ${e.status}');
      debugPrint('Details: ${e.details}');
      debugPrint(stackTrace.toString());
      debugPrint('=========================================');

      if (mounted) {
        setState(() {
          _errorMessage =
              'The AI scanner could not process this image. '
              'Check your internet connection and try again.';
        });
      }
    } catch (e, stackTrace) {
      debugPrint('========== SCANNER ERROR ==========');
      debugPrint(e.toString());
      debugPrint(stackTrace.toString());
      debugPrint('===================================');

      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      ocrService.dispose();

      if (mounted) {
        setState(() {
          _isProcessing = false;
          _processingMessage = 'Preparing image...';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    if (widget.imageFile == null) {
      return Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          centerTitle: true,
          title: const Text(
            'Preview',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.image_not_supported_outlined,
                  size: 64,
                  color: colors.outline,
                ),
                const SizedBox(height: 16),
                Text(
                  'No image provided',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  'Please capture or pick an image first.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.outline),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: () => context.go(AppRoutes.scanner),
                  icon: const Icon(Icons.camera_alt_rounded, size: 20),
                  label: const Text('Go to Scanner'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(200, 52),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        title: const Text(
          'Scan Preview',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        leadingWidth: 64,
        leading: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: IconButton.filledTonal(
            onPressed: _isProcessing
                ? null
                : () => context.go(AppRoutes.scanner),
            icon: const Icon(Icons.arrow_back_rounded, size: 20),
            style: IconButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Column(
            children: [
              Expanded(child: _buildPreview(colors)),
              const SizedBox(height: 20),
              _buildErrorBanner(colors),
              _buildActions(colors),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 15,
                    color: colors.outline,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Gemini AI will analyze the form after OCR.',
                      style: TextStyle(color: colors.outline, fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPreview(ColorScheme colors) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: colors.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withAlpha(20),
            blurRadius: 28,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(
              color: colors.surfaceContainerHighest,
              child: kIsWeb
                  ? Image.network(widget.imageFile!.path, fit: BoxFit.contain)
                  : Image.file(
                      File(widget.imageFile!.path),
                      fit: BoxFit.contain,
                    ),
            ),
            IgnorePointer(
              child: CustomPaint(
                painter: _ScanCornersPainter(
                  color: colors.primary.withAlpha(170),
                ),
              ),
            ),
            if (_isProcessing)
              Positioned.fill(
                child: Container(
                  color: Colors.black.withAlpha(140),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(
                          height: 44,
                          width: 44,
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: Text(
                            _processingMessage,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorBanner(ColorScheme colors) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: _errorMessage == null
          ? const SizedBox.shrink()
          : Container(
              key: const ValueKey('error-banner'),
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: colors.errorContainer,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    color: colors.onErrorContainer,
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _errorMessage!,
                      style: TextStyle(
                        color: colors.onErrorContainer,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildActions(ColorScheme colors) {
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );

    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _isProcessing
                ? null
                : () => context.go(AppRoutes.scanner),
            icon: const Icon(Icons.camera_alt_rounded, size: 20),
            label: const Text('Retake'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
              shape: buttonShape,
              side: BorderSide(color: colors.outlineVariant),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton.icon(
            onPressed: _isProcessing ? null : _extractText,
            icon: _isProcessing
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.auto_awesome_rounded, size: 20),
            label: const Text('Scan with AI'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
              shape: buttonShape,
            ),
          ),
        ),
      ],
    );
  }
}

class _ScanCornersPainter extends CustomPainter {
  final Color color;

  _ScanCornersPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    const len = 26.0;
    const inset = 14.0;

    final w = size.width;
    final h = size.height;

    canvas.drawPath(
      Path()
        ..moveTo(inset, inset + len)
        ..lineTo(inset, inset)
        ..lineTo(inset + len, inset),
      paint,
    );

    canvas.drawPath(
      Path()
        ..moveTo(w - inset - len, inset)
        ..lineTo(w - inset, inset)
        ..lineTo(w - inset, inset + len),
      paint,
    );

    canvas.drawPath(
      Path()
        ..moveTo(inset, h - inset - len)
        ..lineTo(inset, h - inset)
        ..lineTo(inset + len, h - inset),
      paint,
    );

    canvas.drawPath(
      Path()
        ..moveTo(w - inset - len, h - inset)
        ..lineTo(w - inset, h - inset)
        ..lineTo(w - inset, h - inset - len),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _ScanCornersPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}
