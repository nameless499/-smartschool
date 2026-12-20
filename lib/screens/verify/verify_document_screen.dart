import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:printing/printing.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../routes/app_routes.dart';
import '../../services/document_stamp.dart';

/// Checks a printed e-copy. Public: the QR code on an e-copy opens this
/// page with its code, and anyone can type a code in. It shows the original
/// the Registrar released, to compare the printout with.
class VerifyDocumentScreen extends StatefulWidget {
  final String? code;

  const VerifyDocumentScreen({super.key, this.code});

  @override
  State<VerifyDocumentScreen> createState() => _VerifyDocumentScreenState();
}

enum _Result { none, valid, replaced, notFound, error }

class _VerifyDocumentScreenState extends State<VerifyDocumentScreen> {
  static const Color _brandGreen = Color(0xFF006633);
  static const Color _brandGreenDark = Color(0xFF004D26);
  static const Color _bg = Color(0xFFF3F7F5);

  final _codeController = TextEditingController();
  bool _checking = false;
  _Result _result = _Result.none;
  String _checkedCode = '';
  Map<String, dynamic> _data = const {};

  @override
  void initState() {
    super.initState();
    final code = DocumentStamp.normalize(widget.code ?? '');
    if (code.isNotEmpty) {
      _codeController.text = DocumentStamp.display(code);
      WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    }
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final code = DocumentStamp.normalize(_codeController.text);
    if (code.isEmpty) return;
    FocusScope.of(context).unfocus();

    setState(() {
      _checking = true;
      _checkedCode = code;
    });

    var result = _Result.error;
    var data = const <String, dynamic>{};
    try {
      final response = await Supabase.instance.client.functions.invoke(
        'verify-document',
        body: {'code': code},
      );
      final body = response.data;
      if (body is Map) {
        data = Map<String, dynamic>.from(body);
        result = data['found'] != true
            ? _Result.notFound
            : data['status'] == 'valid'
            ? _Result.valid
            : _Result.replaced;
      }
    } catch (_) {
      result = _Result.error;
    }

    if (!mounted) return;
    setState(() {
      _checking = false;
      _result = result;
      _data = data;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: _brandGreenDark),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go(AppRoutes.landing),
        ),
        title: Text(
          'Verify a Document',
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.w600,
            color: _brandGreenDark,
            fontSize: 20,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _codeCard(),
                const SizedBox(height: 16),
                if (_checking)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                      child: CircularProgressIndicator(color: _brandGreen),
                    ),
                  )
                else if (_result != _Result.none)
                  _resultCard(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _card({required Widget child}) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      boxShadow: [
        BoxShadow(
          color: _brandGreen.withValues(alpha: 0.05),
          blurRadius: 20,
          offset: const Offset(0, 10),
        ),
      ],
    ),
    child: child,
  );

  Widget _codeCard() => _card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Every e-copy released by the Medina College Registrar has a QR '
          'code and a check code at the bottom. Scan the QR code with your '
          'phone camera, or type the code here.',
          style: GoogleFonts.poppins(fontSize: 13, color: Colors.grey.shade700),
        ),
        const SizedBox(height: 16),
        // The button is always as tall as the code box.
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: TextField(
                  controller: _codeController,
                  textCapitalization: TextCapitalization.characters,
                  onSubmitted: (_) => _check(),
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    letterSpacing: 2,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: InputDecoration(
                    hintText: 'e.g. 7KQ2M-9XD4P',
                    hintStyle: GoogleFonts.poppins(
                      fontSize: 16,
                      letterSpacing: 1,
                      color: Colors.grey.shade400,
                    ),
                    filled: true,
                    fillColor: Colors.grey.shade50,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: Colors.grey.shade200),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: Colors.grey.shade200),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton(
                onPressed: _checking ? null : _check,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _brandGreen,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Text(
                  'Verify',
                  style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _banner(Color color, IconData icon, String title, String text) =>
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.poppins(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      color: color,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    text,
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      color: Colors.grey.shade800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _resultCard() {
    switch (_result) {
      case _Result.notFound:
        return _card(
          child: _banner(
            Colors.red.shade700,
            Icons.cancel_rounded,
            'No document has the code ${DocumentStamp.display(_checkedCode)}',
            'Check that the code was typed correctly. If it was, this '
                'printout was not released by the Medina College Registrar '
                'through SmartSchool. Contact the Registrar\'s Office.',
          ),
        );
      case _Result.error:
        return _card(
          child: _banner(
            Colors.grey.shade700,
            Icons.wifi_off_rounded,
            "Couldn't check the code",
            'Check your connection and try again.',
          ),
        );
      case _Result.none:
        return const SizedBox.shrink();
      case _Result.valid:
      case _Result.replaced:
        break;
    }

    final valid = _result == _Result.valid;
    final released = DateTime.tryParse(_data['releasedAt']?.toString() ?? '');
    final requested = DateTime.tryParse(_data['requestedAt']?.toString() ?? '');
    final studentStatus = switch (_data['studentCategory']) {
      'Student' => 'Current Student',
      'Inactive' => 'Inactive Student',
      'Alumni' => 'Alumni',
      'Former' => 'Former Student',
      _ => null,
    };
    final fileUrl = _data['fileUrl']?.toString();

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          valid
              ? _banner(
                  _brandGreen,
                  Icons.verified_rounded,
                  'Released by the Medina College Registrar',
                  'This code is real. Now compare the printout with the '
                      'original below: every name, date and grade must be '
                      'the same. If anything is different, the printout was '
                      'changed.',
                )
              : _banner(
                  Colors.orange.shade800,
                  Icons.history_rounded,
                  'This is an old copy',
                  'The Registrar has since replaced or withdrawn this copy. '
                      'Ask the student for the latest copy, or contact the '
                      'Registrar\'s Office.',
                ),
          const SizedBox(height: 16),
          _row('Document', _data['documentName']),
          _row('Name', _data['studentName']),
          if (studentStatus != null)
            _row('Student status', studentStatus, note: 'when requested'),
          _row('Reference no.', _data['requestNumber']),
          if (requested != null)
            _row(
              'Requested on',
              DateFormat('MMMM d, y').format(requested.toLocal()),
              note: DateFormat('h:mm a').format(requested.toLocal()),
            ),
          _row(
            'Released on',
            released == null
                ? ''
                : DateFormat('MMMM d, y').format(released.toLocal()),
          ),
          _row('Check code', DocumentStamp.display(_checkedCode)),
          const SizedBox(height: 16),
          if (fileUrl != null) ...[
            Text(
              'The original',
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w600,
                color: _brandGreenDark,
              ),
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Container(
                color: Colors.grey.shade100,
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: _data['isPdf'] == true
                    ? _PdfPages(url: fileUrl)
                    : InteractiveViewer(
                        maxScale: 5,
                        child: Image.network(
                          fileUrl,
                          fit: BoxFit.contain,
                          loadingBuilder: (context, child, progress) =>
                              progress == null
                              ? child
                              : const Padding(
                                  padding: EdgeInsets.all(40),
                                  child: Center(
                                    child: CircularProgressIndicator(
                                      color: _brandGreen,
                                    ),
                                  ),
                                ),
                          errorBuilder: (context, error, stack) => Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              "Couldn't show the original here. Use Open full size.",
                              style: GoogleFonts.poppins(fontSize: 13),
                            ),
                          ),
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => launchUrl(
                  Uri.parse(fileUrl),
                  mode: LaunchMode.externalApplication,
                ),
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: const Text('Open full size'),
                style: TextButton.styleFrom(
                  foregroundColor: _brandGreen,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// One line of details. The label and the value sit on the same text line,
  /// and [note] goes in smaller grey text under the value.
  Widget _row(String label, Object? value, {String? note}) => Container(
    padding: const EdgeInsets.symmetric(vertical: 9),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: Colors.grey.shade200)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        SizedBox(
          width: 112,
          child: Text(
            label,
            style: GoogleFonts.poppins(
              fontSize: 13,
              color: Colors.grey.shade600,
            ),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value?.toString() ?? '',
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (note != null)
                Text(
                  note,
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: Colors.grey.shade600,
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// The pages of a PDF, drawn as pictures so they show on the phone and the
/// website alike. If they can't be drawn, "Open full size" still works.
class _PdfPages extends StatefulWidget {
  final String url;

  const _PdfPages({required this.url});

  @override
  State<_PdfPages> createState() => _PdfPagesState();
}

class _PdfPagesState extends State<_PdfPages> {
  late final Future<List<Uint8List>> _pages = _load();

  Future<List<Uint8List>> _load() async {
    final response = await http.get(Uri.parse(widget.url));
    if (response.statusCode != 200)
      throw Exception('HTTP ${response.statusCode}');
    return [
      await for (final page in Printing.raster(response.bodyBytes, dpi: 110))
        await page.toPng(),
    ];
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Uint8List>>(
    future: _pages,
    builder: (context, snap) {
      if (snap.hasError) {
        return Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            "Couldn't show the original here. Use Open full size.",
            style: GoogleFonts.poppins(fontSize: 13),
          ),
        );
      }
      if (!snap.hasData) {
        return const Padding(
          padding: EdgeInsets.all(40),
          child: Center(
            child: CircularProgressIndicator(color: Color(0xFF006633)),
          ),
        );
      }
      return InteractiveViewer(
        maxScale: 5,
        child: Column(
          children: [
            for (final (i, png) in snap.data!.indexed) ...[
              if (i > 0) const SizedBox(height: 8),
              Image.memory(png, fit: BoxFit.contain),
            ],
          ],
        ),
      );
    },
  );
}
