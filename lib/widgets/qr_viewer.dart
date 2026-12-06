import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_alerts.dart';

const Color _brandGreen = Color(0xFF006633);

/// A payment QR code that opens large when tapped, with a Save QR button.
class TappableQr extends StatelessWidget {
  const TappableQr({
    super.key,
    required this.assetPath,
    required this.title,
    this.size = 210,
  });

  final String assetPath;
  final String title;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () =>
                showQrViewer(context, assetPath: assetPath, title: title),
            child: Container(
              width: size,
              height: size,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: _qrImage(assetPath),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.zoom_in_rounded, size: 15, color: Colors.grey.shade600),
            const SizedBox(width: 4),
            Text(
              'Tap the QR to enlarge and save it',
              style: GoogleFonts.poppins(
                fontSize: 10.5,
                color: Colors.grey.shade600,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

Widget _qrImage(String assetPath) {
  return Image.asset(
    assetPath,
    fit: BoxFit.contain,
    errorBuilder: (context, error, stackTrace) => Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.qr_code_2_rounded, size: 65, color: Colors.grey.shade400),
        const SizedBox(height: 8),
        Text(
          'School QR not configured',
          textAlign: TextAlign.center,
          style: GoogleFonts.poppins(fontSize: 11, color: Colors.grey.shade600),
        ),
      ],
    ),
  );
}

/// Full-screen QR: pinch to zoom, and save the image to the phone.
Future<void> showQrViewer(
  BuildContext context, {
  required String assetPath,
  required String title,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black87,
    builder: (dialogContext) =>
        _QrViewerDialog(assetPath: assetPath, title: title),
  );
}

class _QrViewerDialog extends StatefulWidget {
  const _QrViewerDialog({required this.assetPath, required this.title});

  final String assetPath;
  final String title;

  @override
  State<_QrViewerDialog> createState() => _QrViewerDialogState();
}

class _QrViewerDialogState extends State<_QrViewerDialog> {
  bool _saving = false;
  String? _status;

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _status = null;
    });

    try {
      final data = await rootBundle.load(widget.assetPath);
      final bytes = data.buffer.asUint8List();
      final name = widget.title.toLowerCase().replaceAll(RegExp(r'\W+'), '_');

      String? savedTo;

      if (kIsWeb) {
        // Browsers download the file.
        savedTo = await FileSaver.instance.saveFile(
          name: name,
          bytes: bytes,
          fileExtension: 'png',
          mimeType: MimeType.png,
        );
      } else {
        // Phones ask where to save it (e.g. Pictures or Downloads).
        savedTo = await FileSaver.instance.saveAs(
          name: name,
          bytes: bytes,
          fileExtension: 'png',
          mimeType: MimeType.png,
        );
      }

      if (!mounted) return;

      setState(() {
        _status = savedTo == null || savedTo.isEmpty
            ? 'Saving was cancelled.'
            : 'QR code saved.';
      });
    } catch (e) {
      if (!mounted) return;
      await showAppAlert(
        context,
        title: 'QR not saved',
        message:
            'The QR code could not be saved. You can take a '
            'screenshot instead.',
        kind: AlertKind.error,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final qrSize = (size.shortestSide - 48).clamp(220.0, 520.0);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      child: Builder(
        builder: (context) => Material(
          color: Colors.transparent,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: GoogleFonts.poppins(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                width: qrSize,
                height: qrSize,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: InteractiveViewer(
                  maxScale: 4,
                  child: _qrImage(widget.assetPath),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: qrSize,
                height: 50,
                child: FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: _brandGreen,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.download_rounded),
                  label: Text(
                    'Save QR',
                    style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              if (_status != null) ...[
                const SizedBox(height: 8),
                Text(
                  _status!,
                  style: GoogleFonts.poppins(
                    color: Colors.greenAccent.shade100,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                'Pinch to zoom. Open the saved image in your '
                'payment app to pay.',
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(color: Colors.white70, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
