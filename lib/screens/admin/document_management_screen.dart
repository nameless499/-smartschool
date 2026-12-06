import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/document_type.dart';
import '../../repositories/document_type_repository.dart';
import '../../widgets/app_drawer.dart';

class DocumentManagementScreen extends StatefulWidget {
  const DocumentManagementScreen({super.key});

  @override
  State<DocumentManagementScreen> createState() =>
      _DocumentManagementScreenState();
}

class _DocumentManagementScreenState extends State<DocumentManagementScreen> {
  final DocumentTypeRepository _repository = DocumentTypeRepository();
  final TextEditingController _searchController = TextEditingController();

  static const Color primary = Color(0xFF176B3A);
  static const Color secondary = Color(0xFF2E9B61);
  static const Color background = Color(0xFFF5F8F6);
  static const Color darkText = Color(0xFF24382D);
  static const Color mutedText = Color(0xFF78877E);
  static const Color borderColor = Color(0xFFE8EEE9);

  static const int pageSize = 20;

  List<DocumentType> _documents = [];

  bool _isLoading = true;
  String _selectedFilter = 'All';
  int _currentPage = 0;

  int get _activeCount =>
      _documents.where((document) => document.isActive).length;

  int get _inactiveCount => _documents.length - _activeCount;

  List<DocumentType> get _filteredDocuments {
    final search = _searchController.text.trim().toLowerCase();

    return _documents.where((document) {
      final matchesSearch =
          document.name.toLowerCase().contains(search) ||
          document.category.toLowerCase().contains(search);

      final matchesFilter =
          _selectedFilter == 'All' ||
          (_selectedFilter == 'Active' && document.isActive) ||
          (_selectedFilter == 'Inactive' && !document.isActive);

      return matchesSearch && matchesFilter;
    }).toList();
  }

  int get _pageCount => (_filteredDocuments.length / pageSize).ceil();

  List<DocumentType> get _currentPageDocuments {
    final documents = _filteredDocuments;
    final start = _currentPage * pageSize;

    if (start >= documents.length) return [];

    final end = (start + pageSize).clamp(0, documents.length);

    return documents.sublist(start, end);
  }

  @override
  void initState() {
    super.initState();
    _loadDocuments();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // --------------------------------------------------
  // DATA
  // --------------------------------------------------

  Future<void> _loadDocuments() async {
    if (mounted) {
      setState(() => _isLoading = true);
    }

    try {
      final result = await _repository.getAllDocumentTypes();

      if (!mounted) return;

      setState(() {
        _documents = result;
        _isLoading = false;

        if (_currentPage >= _pageCount && _pageCount > 0) {
          _currentPage = _pageCount - 1;
        } else if (_pageCount == 0) {
          _currentPage = 0;
        }
      });
    } catch (e) {
      if (!mounted) return;

      setState(() => _isLoading = false);
      _showMessage('Unable to load documents: $e', error: true);
    }
  }

  void _showMessage(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: GoogleFonts.poppins(fontSize: 12)),
        backgroundColor: error ? Colors.red.shade700 : primary,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _toggleStatus(DocumentType document) async {
    try {
      await _repository.toggleDocumentStatus(document.id, !document.isActive);

      if (!mounted) return;

      _showMessage(
        document.isActive
            ? 'Document deactivated successfully.'
            : 'Document activated successfully.',
      );

      await _loadDocuments();
    } catch (e) {
      if (!mounted) return;
      _showMessage('Unable to update document: $e', error: true);
    }
  }

  // --------------------------------------------------
  // ADD / EDIT DOCUMENT
  // --------------------------------------------------

  Future<void> _showDocumentForm({DocumentType? document}) async {
    final formKey = GlobalKey<FormState>();

    final name = TextEditingController(text: document?.name ?? '');
    final category = TextEditingController(text: document?.category ?? '');
    final price = TextEditingController(
      text: document?.basePrice.toString() ?? '',
    );
    final additionalPrice = TextEditingController(
      text: document?.additionalCopyPrice.toString() ?? '0',
    );
    final description = TextEditingController(
      text: document?.description ?? '',
    );
    final requirements = TextEditingController(
      text: document?.requiredDocuments.join('\n') ?? '',
    );

    bool isActive = document?.isActive ?? true;
    final Set<String> audience = {
      ...(document?.audience ?? DocumentType.categories.toSet()),
    };
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return Dialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 500),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: SingleChildScrollView(
                    child: Form(
                      key: formKey,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                height: 42,
                                width: 42,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEAF4ED),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Icon(
                                  Icons.description_outlined,
                                  color: primary,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      document == null
                                          ? 'Add Document'
                                          : 'Edit Document',
                                      style: GoogleFonts.poppins(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700,
                                        color: darkText,
                                      ),
                                    ),
                                    Text(
                                      'Enter the document information below.',
                                      style: GoogleFonts.poppins(
                                        fontSize: 11,
                                        color: mutedText,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                onPressed: isSaving
                                    ? null
                                    : () => Navigator.pop(dialogContext),
                                icon: const Icon(Icons.close),
                              ),
                            ],
                          ),

                          const SizedBox(height: 22),

                          _sectionLabel('DOCUMENT INFORMATION'),
                          const SizedBox(height: 12),

                          _formField(name, 'Document Name', required: true),
                          const SizedBox(height: 14),

                          _formField(category, 'Category', required: true),
                          const SizedBox(height: 14),

                          // Who may request it: any combination of current
                          // students, alumni and former students. Enforced
                          // in the database as well.
                          Text(
                            'Available To',
                            style: GoogleFonts.poppins(
                              fontSize: 12,
                              color: Colors.grey.shade700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              for (final c in DocumentType.categories)
                                FilterChip(
                                  label: Text(
                                    DocumentType.categoryNames[c]!,
                                    style: GoogleFonts.poppins(fontSize: 12),
                                  ),
                                  selected: audience.contains(c),
                                  onSelected: isSaving
                                      ? null
                                      : (on) => setDialogState(() {
                                          // At least one group must remain.
                                          if (on) {
                                            audience.add(c);
                                          } else if (audience.length > 1) {
                                            audience.remove(c);
                                          }
                                        }),
                                ),
                            ],
                          ),
                          const SizedBox(height: 14),

                          _formField(description, 'Description', maxLines: 2),

                          const SizedBox(height: 22),

                          _sectionLabel('PRICING'),
                          const SizedBox(height: 12),

                          Row(
                            children: [
                              Expanded(
                                child: _formField(
                                  price,
                                  'Base Price (₱)',
                                  required: true,
                                  numeric: true,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _formField(
                                  additionalPrice,
                                  'Extra Copy (₱)',
                                  numeric: true,
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 22),

                          _sectionLabel('REQUIREMENTS'),
                          const SizedBox(height: 12),

                          _formField(
                            requirements,
                            'One requirement per line',
                            maxLines: 4,
                          ),

                          const SizedBox(height: 12),

                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: background,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              title: Text(
                                'Document availability',
                                style: GoogleFonts.poppins(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: darkText,
                                ),
                              ),
                              subtitle: Text(
                                isActive
                                    ? 'Available for student requests'
                                    : 'Unavailable for new requests',
                                style: GoogleFonts.poppins(
                                  fontSize: 10,
                                  color: mutedText,
                                ),
                              ),
                              value: isActive,
                              activeThumbColor: primary,
                              onChanged: (value) {
                                setDialogState(() => isActive = value);
                              },
                            ),
                          ),

                          const SizedBox(height: 22),

                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: isSaving
                                      ? null
                                      : () => Navigator.pop(dialogContext),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: darkText,
                                    side: const BorderSide(color: borderColor),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 13,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                  ),
                                  child: Text(
                                    'Cancel',
                                    style: GoogleFonts.poppins(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: ElevatedButton(
                                  onPressed: isSaving
                                      ? null
                                      : () async {
                                          if (!formKey.currentState!
                                              .validate()) {
                                            return;
                                          }

                                          final basePrice = double.tryParse(
                                            price.text.trim(),
                                          );

                                          final extraPrice = double.tryParse(
                                            additionalPrice.text.trim().isEmpty
                                                ? '0'
                                                : additionalPrice.text.trim(),
                                          );

                                          if (basePrice == null ||
                                              extraPrice == null ||
                                              basePrice < 0 ||
                                              extraPrice < 0) {
                                            _showMessage(
                                              'Enter valid prices.',
                                              error: true,
                                            );
                                            return;
                                          }

                                          setDialogState(() => isSaving = true);

                                          final now = DateTime.now();

                                          final newDocument = DocumentType(
                                            id: document?.id ?? '',
                                            name: name.text.trim(),
                                            category: category.text.trim(),
                                            basePrice: basePrice,
                                            additionalCopyPrice: extraPrice,
                                            isActive: isActive,
                                            description:
                                                description.text.trim().isEmpty
                                                ? null
                                                : description.text.trim(),
                                            requiredDocuments: requirements.text
                                                .split('\n')
                                                .map((e) => e.trim())
                                                .where((e) => e.isNotEmpty)
                                                .toList(),
                                            availableTo:
                                                DocumentType.audienceValue(
                                                  audience,
                                                ),
                                            createdAt:
                                                document?.createdAt ?? now,
                                            updatedAt: now,
                                          );

                                          try {
                                            if (document == null) {
                                              await _repository.addDocumentType(
                                                newDocument,
                                              );
                                            } else {
                                              await _repository
                                                  .updateDocumentType(
                                                    newDocument,
                                                  );
                                            }

                                            if (!mounted) return;

                                            Navigator.pop(dialogContext);

                                            _showMessage(
                                              document == null
                                                  ? 'Document added successfully.'
                                                  : 'Document updated successfully.',
                                            );

                                            await _loadDocuments();
                                          } catch (e) {
                                            setDialogState(
                                              () => isSaving = false,
                                            );

                                            _showMessage(
                                              'Unable to save document: $e',
                                              error: true,
                                            );
                                          }
                                        },
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: primary,
                                    foregroundColor: Colors.white,
                                    elevation: 0,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 13,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                  ),
                                  child: isSaving
                                      ? const SizedBox(
                                          height: 17,
                                          width: 17,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white,
                                          ),
                                        )
                                      : Text(
                                          document == null
                                              ? 'Add Document'
                                              : 'Save Changes',
                                          style: GoogleFonts.poppins(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    name.dispose();
    category.dispose();
    price.dispose();
    additionalPrice.dispose();
    description.dispose();
    requirements.dispose();
  }

  Widget _sectionLabel(String label) {
    return Text(
      label,
      style: GoogleFonts.poppins(
        fontSize: 10,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.7,
        color: mutedText,
      ),
    );
  }

  Widget _formField(
    TextEditingController controller,
    String label, {
    bool required = false,
    bool numeric = false,
    int maxLines = 1,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.poppins(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: darkText,
          ),
        ),
        const SizedBox(height: 6),
        TextFormField(
          controller: controller,
          maxLines: maxLines,
          keyboardType: numeric
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          style: GoogleFonts.poppins(fontSize: 12, color: darkText),
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 13,
              vertical: 13,
            ),
            filled: true,
            fillColor: const Color(0xFFFAFCFA),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide: const BorderSide(color: borderColor),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide: const BorderSide(color: borderColor),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide: const BorderSide(color: primary, width: 1.3),
            ),
          ),
          validator: (value) {
            if (required && (value == null || value.trim().isEmpty)) {
              return '$label is required.';
            }

            if (numeric && value != null && value.trim().isNotEmpty) {
              final amount = double.tryParse(value.trim());

              if (amount == null || amount < 0) {
                return 'Enter a valid non-negative amount.';
              }
            }

            return null;
          },
        ),
      ],
    );
  }

  // --------------------------------------------------
  // SUMMARY CARDS
  // --------------------------------------------------

  Widget _summaryCard(String title, int value, IconData icon, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          children: [
            Container(
              height: 42,
              width: 42,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.09),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, color: color, size: 21),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(fontSize: 11, color: mutedText),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$value',
                    style: GoogleFonts.poppins(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      color: darkText,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --------------------------------------------------
  // DOCUMENT TABLE
  // --------------------------------------------------

  Widget _tableText(
    String value, {
    bool bold = false,
    Color? color,
    int maxLines = 1,
  }) {
    return Text(
      value,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: GoogleFonts.poppins(
        fontSize: 11,
        fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
        color: color ?? darkText,
      ),
    );
  }

  Widget _statusBadge(bool active) {
    final color = active ? primary : Colors.grey.shade600;
    final fill = active ? const Color(0xFFEAF5ED) : const Color(0xFFF0F1F0);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        active ? 'Active' : 'Inactive',
        style: GoogleFonts.poppins(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  Widget _tableHeader() {
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(
        color: Color(0xFFF8FAF8),
        border: Border(bottom: BorderSide(color: borderColor)),
      ),
      child: Row(
        children: [
          Expanded(flex: 4, child: _headerText('DOCUMENT')),
          Expanded(flex: 2, child: _headerText('CATEGORY')),
          Expanded(flex: 2, child: _headerText('AVAILABLE TO')),
          Expanded(flex: 2, child: _headerText('BASE PRICE')),
          Expanded(flex: 2, child: _headerText('EXTRA COPY')),
          Expanded(flex: 2, child: _headerText('REQUIREMENTS')),
          Expanded(flex: 2, child: _headerText('STATUS')),
          Expanded(flex: 2, child: _headerText('ACTIONS')),
        ],
      ),
    );
  }

  Widget _headerText(String value) {
    return Text(
      value,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: GoogleFonts.poppins(
        fontSize: 10,
        fontWeight: FontWeight.w700,
        color: mutedText,
        letterSpacing: 0.3,
      ),
    );
  }

  Widget _documentRow(DocumentType document) {
    return Container(
      height: 62,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFF0F3F0))),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Padding(
              padding: const EdgeInsets.only(right: 12),
              child: _tableText(document.name, bold: true, maxLines: 2),
            ),
          ),
          Expanded(flex: 2, child: _tableText(document.category)),
          Expanded(flex: 2, child: _tableText(document.audienceLabel)),
          Expanded(
            flex: 2,
            child: _tableText(document.formattedPrice, bold: true),
          ),
          Expanded(
            flex: 2,
            child: _tableText(
              '₱${document.additionalCopyPrice.toStringAsFixed(2)}',
            ),
          ),
          Expanded(
            flex: 2,
            child: _tableText(
              '${document.requirementCount} items',
              color: mutedText,
            ),
          ),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerLeft,
              child: _statusBadge(document.isActive),
            ),
          ),
          Expanded(
            flex: 2,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Edit document',
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    _showDocumentForm(document: document);
                  },
                  icon: const Icon(
                    Icons.edit_outlined,
                    size: 18,
                    color: primary,
                  ),
                ),
                IconButton(
                  tooltip: document.isActive
                      ? 'Deactivate document'
                      : 'Activate document',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _toggleStatus(document),
                  icon: Icon(
                    document.isActive
                        ? Icons.pause_circle_outline
                        : Icons.play_circle_outline,
                    size: 19,
                    color: document.isActive
                        ? Colors.orange.shade700
                        : secondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDocumentTable() {
    final documents = _currentPageDocuments;

    if (_isLoading) {
      return const Center(child: CircularProgressIndicator(color: primary));
    }

    if (_filteredDocuments.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.description_outlined,
              size: 42,
              color: Colors.grey.shade300,
            ),
            const SizedBox(height: 10),
            Text(
              'No documents found',
              style: GoogleFonts.poppins(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: darkText,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Try changing your search or filter.',
              style: GoogleFonts.poppins(fontSize: 11, color: mutedText),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final tableWidth = constraints.maxWidth < 850
            ? 850.0
            : constraints.maxWidth;

        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: tableWidth,
            child: Column(
              children: [
                _tableHeader(),
                Expanded(
                  child: ListView.builder(
                    itemCount: documents.length,
                    itemBuilder: (context, index) {
                      return _documentRow(documents[index]);
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // --------------------------------------------------
  // PAGINATION
  // --------------------------------------------------

  Widget _buildPagination() {
    final total = _filteredDocuments.length;
    final start = total == 0 ? 0 : (_currentPage * pageSize) + 1;
    final end = ((_currentPage + 1) * pageSize).clamp(0, total);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: borderColor)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Showing $start–$end of $total documents',
              style: GoogleFonts.poppins(fontSize: 10, color: mutedText),
            ),
          ),
          IconButton(
            tooltip: 'Previous page',
            visualDensity: VisualDensity.compact,
            onPressed: _currentPage > 0
                ? () => setState(() => _currentPage--)
                : null,
            icon: const Icon(Icons.chevron_left, size: 21),
          ),
          Text(
            '${_pageCount == 0 ? 0 : _currentPage + 1} / $_pageCount',
            style: GoogleFonts.poppins(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: darkText,
            ),
          ),
          IconButton(
            tooltip: 'Next page',
            visualDensity: VisualDensity.compact,
            onPressed: _currentPage + 1 < _pageCount
                ? () => setState(() => _currentPage++)
                : null,
            icon: const Icon(Icons.chevron_right, size: 21),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------
  // PAGE HEADER
  // --------------------------------------------------

  Widget _buildPageHeader() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 600;

        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Document Management',
                style: GoogleFonts.poppins(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: darkText,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                'Manage academic documents, prices, and requirements.',
                style: GoogleFonts.poppins(fontSize: 11, color: mutedText),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => _showDocumentForm(),
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(
                    'Add Document',
                    style: GoogleFonts.poppins(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                ),
              ),
            ],
          );
        }

        return Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Document Management',
                    style: GoogleFonts.poppins(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      color: darkText,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Manage academic documents, prices, and requirements.',
                    style: GoogleFonts.poppins(fontSize: 12, color: mutedText),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            ElevatedButton.icon(
              onPressed: () => _showDocumentForm(),
              icon: const Icon(Icons.add, size: 18),
              label: Text(
                'Add Document',
                style: GoogleFonts.poppins(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 13,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  // --------------------------------------------------
  // SEARCH AND FILTERS
  // --------------------------------------------------

  Widget _buildSearchField() {
    return SizedBox(
      height: 42,
      child: TextField(
        controller: _searchController,
        onChanged: (_) {
          setState(() => _currentPage = 0);
        },
        style: GoogleFonts.poppins(fontSize: 12, color: darkText),
        decoration: InputDecoration(
          hintText: 'Search by document name or category...',
          hintStyle: GoogleFonts.poppins(
            fontSize: 11,
            color: Colors.grey.shade400,
          ),
          prefixIcon: const Icon(Icons.search, size: 19, color: mutedText),
          suffixIcon: _searchController.text.isNotEmpty
              ? IconButton(
                  tooltip: 'Clear search',
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _currentPage = 0);
                  },
                  icon: const Icon(Icons.close, size: 17),
                )
              : null,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          filled: true,
          fillColor: const Color(0xFFFAFCFA),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(9),
            borderSide: const BorderSide(color: borderColor),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(9),
            borderSide: const BorderSide(color: borderColor),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(9),
            borderSide: const BorderSide(color: primary, width: 1.2),
          ),
        ),
      ),
    );
  }

  Widget _buildFilters() {
    return Wrap(
      spacing: 7,
      children: ['All', 'Active', 'Inactive'].map((filter) {
        final selected = _selectedFilter == filter;

        return ChoiceChip(
          label: Text(
            filter,
            style: GoogleFonts.poppins(
              fontSize: 10,
              fontWeight: FontWeight.w500,
              color: selected ? Colors.white : darkText,
            ),
          ),
          selected: selected,
          showCheckmark: false,
          visualDensity: VisualDensity.compact,
          selectedColor: primary,
          backgroundColor: Colors.white,
          side: BorderSide(color: selected ? primary : borderColor),
          onSelected: (_) {
            setState(() {
              _selectedFilter = filter;
              _currentPage = 0;
            });
          },
        );
      }).toList(),
    );
  }

  // --------------------------------------------------
  // MAIN CONTENT
  // --------------------------------------------------

  Widget _buildContent({required bool desktop}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontalPadding = desktop ? 24.0 : 14.0;
        final verticalPadding = desktop ? 20.0 : 14.0;

        final availableHeight = constraints.maxHeight - (verticalPadding * 2);

        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
            vertical: verticalPadding,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1500),
              child: SizedBox(
                height: availableHeight > 0 ? availableHeight : 0,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildPageHeader(),

                    const SizedBox(height: 18),

                    LayoutBuilder(
                      builder: (context, summaryConstraints) {
                        final compact = summaryConstraints.maxWidth < 650;

                        if (compact) {
                          return Column(
                            children: [
                              Row(
                                children: [
                                  _summaryCard(
                                    'Total Documents',
                                    _documents.length,
                                    Icons.description_outlined,
                                    primary,
                                  ),
                                  const SizedBox(width: 10),
                                  _summaryCard(
                                    'Active Documents',
                                    _activeCount,
                                    Icons.check_circle_outline,
                                    secondary,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  _summaryCard(
                                    'Inactive Documents',
                                    _inactiveCount,
                                    Icons.pause_circle_outline,
                                    Colors.orange.shade700,
                                  ),
                                  const Expanded(child: SizedBox()),
                                ],
                              ),
                            ],
                          );
                        }

                        return Row(
                          children: [
                            _summaryCard(
                              'Total Documents',
                              _documents.length,
                              Icons.description_outlined,
                              primary,
                            ),
                            const SizedBox(width: 12),
                            _summaryCard(
                              'Active Documents',
                              _activeCount,
                              Icons.check_circle_outline,
                              secondary,
                            ),
                            const SizedBox(width: 12),
                            _summaryCard(
                              'Inactive Documents',
                              _inactiveCount,
                              Icons.pause_circle_outline,
                              Colors.orange.shade700,
                            ),
                          ],
                        );
                      },
                    ),

                    const SizedBox(height: 18),

                    Expanded(
                      child: Container(
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(color: borderColor),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                18,
                                14,
                                18,
                                10,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Available Documents',
                                      style: GoogleFonts.poppins(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: darkText,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '${_filteredDocuments.length} records',
                                    style: GoogleFonts.poppins(
                                      fontSize: 11,
                                      color: mutedText,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  IconButton(
                                    tooltip: 'Refresh documents',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: _loadDocuments,
                                    icon: const Icon(
                                      Icons.refresh_rounded,
                                      size: 19,
                                      color: primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            Padding(
                              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                              child: desktop
                                  ? Row(
                                      children: [
                                        Expanded(child: _buildSearchField()),
                                        const SizedBox(width: 14),
                                        _buildFilters(),
                                      ],
                                    )
                                  : Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        _buildSearchField(),
                                        const SizedBox(height: 10),
                                        _buildFilters(),
                                      ],
                                    ),
                            ),

                            const Divider(height: 1, color: borderColor),

                            Expanded(child: _buildDocumentTable()),

                            _buildPagination(),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // --------------------------------------------------
  // DESKTOP TOP TOOLBAR
  // --------------------------------------------------

  Widget _buildToolbar() {
    return SafeArea(
      bottom: false,
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(bottom: BorderSide(color: borderColor)),
        ),
        child: Row(
          children: [
            const Spacer(),
            IconButton(
              tooltip: 'Refresh',
              onPressed: _loadDocuments,
              icon: const Icon(Icons.refresh_rounded, color: primary, size: 20),
            ),
            const SizedBox(width: 10),
            const Icon(
              Icons.admin_panel_settings_outlined,
              color: primary,
              size: 20,
            ),
            const SizedBox(width: 8),
            Text(
              'Administrator',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.poppins(
                fontSize: 12,
                color: darkText,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --------------------------------------------------
  // RESPONSIVE LAYOUT
  // --------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 900;

        if (isDesktop) {
          return Scaffold(
            backgroundColor: background,
            body: Stack(
              children: [
                Positioned.fill(
                  left: 282,
                  child: Column(
                    children: [
                      _buildToolbar(),
                      Expanded(child: _buildContent(desktop: true)),
                    ],
                  ),
                ),
                const Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  child: AppDrawer(sidebarMode: true),
                ),
              ],
            ),
          );
        }

        return Scaffold(
          backgroundColor: background,
          drawer: Drawer(
            width: 270,
            backgroundColor: Colors.white,
            child: SafeArea(child: AppDrawer()),
          ),
          appBar: AppBar(
            toolbarHeight: 72,
            automaticallyImplyLeading: true,
            backgroundColor: Colors.white,
            elevation: 0,
            scrolledUnderElevation: 0,
            surfaceTintColor: Colors.white,
            iconTheme: const IconThemeData(color: primary),
            titleSpacing: 8,
            title: Text(
              'Document Management',
              maxLines: 2,
              softWrap: true,
              overflow: TextOverflow.visible,
              style: GoogleFonts.poppins(
                fontSize: 14,
                height: 1.25,
                fontWeight: FontWeight.w600,
                color: darkText,
              ),
            ),
            actions: [
              IconButton(
                tooltip: 'Refresh documents',
                onPressed: _loadDocuments,
                icon: const Icon(Icons.refresh_rounded, color: primary),
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: SafeArea(top: false, child: _buildContent(desktop: false)),
        );
      },
    );
  }
}
