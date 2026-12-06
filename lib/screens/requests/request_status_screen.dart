import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../providers/auth_provider.dart';
import '../../repositories/document_request_repository.dart';
import '../../models/document_request.dart';
import '../../widgets/notification_bell.dart';
import '../../widgets/requirements_section.dart';
import '../../widgets/student_bottom_nav_bar.dart';
import '../../routes/app_routes.dart';
import '../../widgets/load_when_profile_ready.dart';
import '../../widgets/pagination_bar.dart';

class RequestStatusScreen extends StatefulWidget {
  const RequestStatusScreen({super.key});

  @override
  State<RequestStatusScreen> createState() => _RequestStatusScreenState();
}

class _RequestStatusScreenState extends State<RequestStatusScreen>
    with LoadWhenProfileReady {
  final DocumentRequestRepository _repository = DocumentRequestRepository();

  final TextEditingController _searchController = TextEditingController();

  List<DocumentRequest> _allRequests = [];
  List<DocumentRequest> _filteredRequests = [];

  bool _isLoading = true;

  String _searchQuery = '';
  String _selectedDocument = 'All Documents';

  List<String> _availableDocuments = ['All Documents'];

  /// Current page of [_filteredRequests], 0-based.
  int _page = 0;
  String _lastFilterKey = '';
  final ScrollController _listScroll = ScrollController();

  static const Color _brandGreen = Color(0xFF006633);
  static const Color _brandGreenDark = Color(0xFF004D26);
  static const Color _bgColor = Color(0xFFF3F7F5);

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_applyFilterAndSearch);
  }

  @override
  void onProfileReady() => _loadRequests();

  @override
  void dispose() {
    _searchController.removeListener(_applyFilterAndSearch);
    _searchController.dispose();
    _listScroll.dispose();
    super.dispose();
  }

  // =====================================================
  // LOAD STUDENT REQUESTS
  // =====================================================

  Future<void> _loadRequests() async {
    if (!mounted) return;

    setState(() => _isLoading = true);

    try {
      final email = context.read<AuthProvider>().profile?.email;

      if (email == null || email.trim().isEmpty) {
        if (mounted) {
          setState(() {
            _allRequests = [];
            _filteredRequests = [];
            _isLoading = false;
          });
        }
        return;
      }

      final requests = await _repository.getStudentRequests(email);

      if (!mounted) return;

      final uniqueDocs = requests
          .map((request) => request.documentName)
          .toSet()
          .toList();

      uniqueDocs.sort();

      setState(() {
        _allRequests = requests;
        _availableDocuments = ['All Documents', ...uniqueDocs];

        if (!_availableDocuments.contains(_selectedDocument)) {
          _selectedDocument = 'All Documents';
        }

        _isLoading = false;
      });

      _applyFilterAndSearch();
    } catch (error) {
      if (!mounted) return;

      setState(() => _isLoading = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Unable to load requests. Please try again.',
            style: GoogleFonts.poppins(fontSize: 13),
          ),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  // =====================================================
  // SEARCH AND FILTER
  // =====================================================

  void _applyFilterAndSearch() {
    if (!mounted) return;

    final query = _searchController.text.toLowerCase().trim();

    final filtered = _allRequests.where((req) {
      final matchesDocument =
          _selectedDocument == 'All Documents' ||
          req.documentName == _selectedDocument;

      final matchesSearch =
          req.documentName.toLowerCase().contains(query) ||
          req.requestNumber.toLowerCase().contains(query);

      return matchesDocument && matchesSearch;
    }).toList();

    filtered.sort((a, b) => b.createdAt.compareTo(a.createdAt));

    // A new search or document filter starts again at page 1; a reload (or
    // the search box firing on a cursor move) keeps the current page.
    final filterKey = '$query|$_selectedDocument';
    final filterChanged = filterKey != _lastFilterKey;
    _lastFilterKey = filterKey;

    setState(() {
      _searchQuery = query;
      _filteredRequests = filtered;
      _page = filterChanged
          ? 0
          : PaginationBar.clampPage(_page, filtered.length);
    });
    if (filterChanged && _listScroll.hasClients) _listScroll.jumpTo(0);
  }

  void _goToPage(int page) {
    setState(() => _page = page);
    if (_listScroll.hasClients) _listScroll.jumpTo(0);
  }

  // =====================================================
  // STATUS COLORS AND ICONS
  // =====================================================

  Color _statusColor(String status) {
    switch (status.toLowerCase().trim()) {
      case 'pending':
        return Colors.orange;
      case 'processing':
        return Colors.blue;
      case 'ready for pickup':
      case 'ready for release':
        return Colors.deepPurple;
      case 'completed':
        return Colors.green;
      case 'rejected':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  IconData _statusIcon(String status) {
    switch (status.toLowerCase().trim()) {
      case 'pending':
        return Icons.pending_actions_rounded;
      case 'processing':
        return Icons.autorenew_rounded;
      case 'ready for pickup':
      case 'ready for release':
        return Icons.inventory_2_rounded;
      case 'completed':
        return Icons.check_circle_rounded;
      case 'rejected':
        return Icons.cancel_rounded;
      default:
        return Icons.info_rounded;
    }
  }

  // =====================================================
  // MAIN SCREEN
  // =====================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgColor,
      appBar: AppBar(
        title: Text(
          'My Requests',
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.w600,
            color: _brandGreenDark,
            fontSize: 20,
          ),
        ),
        backgroundColor: _bgColor,
        elevation: 0,
        centerTitle: true,
        automaticallyImplyLeading: false,
        iconTheme: const IconThemeData(color: _brandGreenDark),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Filter by Document',
            icon: const Icon(Icons.filter_list_rounded, color: _brandGreenDark),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            onSelected: (value) {
              setState(() => _selectedDocument = value);
              _applyFilterAndSearch();
            },
            itemBuilder: (context) {
              return _availableDocuments.map((doc) {
                final isSelected = _selectedDocument == doc;

                return PopupMenuItem<String>(
                  value: doc,
                  child: Row(
                    children: [
                      if (isSelected)
                        const Icon(
                          Icons.check_rounded,
                          size: 18,
                          color: _brandGreen,
                        )
                      else
                        const SizedBox(width: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          doc,
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            fontWeight: isSelected
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList();
            },
          ),
          const NotificationBell(),
          const SizedBox(width: 8),
        ],
      ),
      bottomNavigationBar: const StudentBottomNavBar(currentIndex: 1),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: _brandGreen))
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: TextField(
                    controller: _searchController,
                    style: GoogleFonts.poppins(fontSize: 14),
                    decoration: InputDecoration(
                      hintText: 'Search document or ref no...',
                      hintStyle: GoogleFonts.poppins(
                        color: Colors.grey.shade400,
                        fontSize: 13,
                      ),
                      prefixIcon: const Icon(
                        Icons.search,
                        color: _brandGreen,
                        size: 22,
                      ),
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear, color: Colors.grey),
                              onPressed: () {
                                _searchController.clear();
                              },
                            )
                          : null,
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(vertical: 14),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(color: Colors.grey.shade200),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: const BorderSide(
                          color: _brandGreen,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: _filteredRequests.isEmpty
                      ? _buildEmptyState()
                      : RefreshIndicator(
                          onRefresh: _loadRequests,
                          color: _brandGreen,
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              // Phones: one stacked card per request, so the
                              // document name and date are not cut off.
                              final compact = constraints.maxWidth < 600;
                              final rows = PaginationBar.slice(
                                _filteredRequests,
                                _page,
                              );
                              final header = compact ? 0 : 1;

                              return ListView.builder(
                                controller: _listScroll,
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  8,
                                  16,
                                  16,
                                ),
                                itemCount: rows.length + header,
                                itemBuilder: (context, index) {
                                  if (index < header) {
                                    return _buildTableHeader();
                                  }
                                  final req = rows[index - header];
                                  return compact
                                      ? _buildCompactRow(req)
                                      : _buildTableRow(req);
                                },
                              );
                            },
                          ),
                        ),
                ),
                if (PaginationBar.pageCount(_filteredRequests.length) > 1)
                  Container(
                    color: Colors.white,
                    child: PaginationBar(
                      page: _page,
                      totalItems: _filteredRequests.length,
                      onPageChanged: _goToPage,
                      color: _brandGreen,
                      padding: const EdgeInsets.fromLTRB(16, 2, 8, 2),
                    ),
                  ),
              ],
            ),
    );
  }

  // =====================================================
  // EMPTY STATE
  // =====================================================

  Widget _buildEmptyState() {
    final isFiltering =
        _searchQuery.isNotEmpty || _selectedDocument != 'All Documents';

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: _brandGreen.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(
              isFiltering
                  ? Icons.filter_list_off_rounded
                  : Icons.receipt_long_rounded,
              size: 64,
              color: _brandGreen,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            isFiltering ? 'No matching requests found' : 'No requests yet',
            style: GoogleFonts.poppins(
              color: _brandGreenDark,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            isFiltering
                ? 'Try adjusting your search or filter.'
                : 'Any document requests you make will appear here.',
            style: GoogleFonts.poppins(
              color: Colors.grey.shade600,
              fontSize: 14,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  // =====================================================
  // REQUEST TABLE HEADER
  // =====================================================

  Widget _buildTableHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          _buildHeaderText('Document', flex: 3),
          _buildHeaderText('Date', flex: 2),
          _buildHeaderText('Amount', flex: 2),
          _buildHeaderText('Status', flex: 2),
          const SizedBox(width: 20),
        ],
      ),
    );
  }

  Widget _buildHeaderText(String text, {required int flex}) {
    return Expanded(
      flex: flex,
      child: Text(
        text,
        style: GoogleFonts.poppins(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: Colors.grey.shade600,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  // =====================================================
  // REQUEST TABLE ROW
  // =====================================================

  Widget _buildTableRow(DocumentRequest req) {
    final color = _statusColor(req.status);

    return InkWell(
      onTap: () => _showRequestDetails(req),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.grey.shade100),
        ),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    req.documentName,
                    style: GoogleFonts.poppins(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      color: Colors.black87,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    req.requestNumber,
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      color: Colors.grey.shade500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 2,
              child: Text(
                DateFormat('MMM d, yyyy').format(req.createdAt.toLocal()),
                style: GoogleFonts.poppins(fontSize: 13, color: Colors.black54),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Expanded(
              flex: 2,
              child: Text(
                '₱${req.totalAmount.toStringAsFixed(2)}',
                style: GoogleFonts.poppins(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  color: _brandGreenDark,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Expanded(
              flex: 2,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      req.status.toUpperCase(),
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(
              width: 20,
              child: Icon(
                Icons.chevron_right_rounded,
                color: Colors.grey,
                size: 20,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // =====================================================
  // REQUEST CARD (PHONES)
  // =====================================================

  Widget _buildCompactRow(DocumentRequest req) {
    final color = _statusColor(req.status);

    return InkWell(
      onTap: () => _showRequestDetails(req),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.grey.shade100),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    req.documentName,
                    style: GoogleFonts.poppins(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      color: Colors.black87,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${req.requestNumber} · '
                    '${DateFormat('MMM d, yyyy').format(req.createdAt.toLocal())}',
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      color: Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '₱${req.totalAmount.toStringAsFixed(2)}',
                  style: GoogleFonts.poppins(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: _brandGreenDark,
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    req.status.toUpperCase(),
                    style: GoogleFonts.poppins(
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                ),
              ],
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: Colors.grey,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  // =====================================================
  // REQUEST DETAILS BOTTOM SHEET
  // =====================================================

  void _showRequestDetails(DocumentRequest req) {
    final color = _statusColor(req.status);
    final icon = _statusIcon(req.status);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return DraggableScrollableSheet(
          initialChildSize: 0.90,
          minChildSize: 0.5,
          maxChildSize: 0.97,
          builder: (_, controller) {
            return Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: Column(
                children: [
                  Container(
                    margin: const EdgeInsets.only(top: 12),
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(icon, color: color, size: 28),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                req.documentName,
                                style: GoogleFonts.poppins(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                'Ref: ${req.requestNumber}',
                                style: GoogleFonts.poppins(
                                  fontSize: 12,
                                  color: Colors.grey[600],
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            Navigator.pop(sheetContext);
                          },
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView(
                      controller: controller,
                      padding: const EdgeInsets.all(20),
                      children: [
                        _buildDetailRow(
                          Icons.flag_rounded,
                          'Request Status',
                          req.status.toUpperCase(),
                          color: color,
                        ),
                        _buildDetailRow(
                          Icons.payments_rounded,
                          'Amount',
                          '₱${req.totalAmount.toStringAsFixed(2)}',
                        ),
                        _buildDetailRow(
                          req.isPaid
                              ? Icons.check_circle_rounded
                              : req.paymentStatus.toLowerCase() ==
                                    'pending verification'
                              ? Icons.hourglass_top_rounded
                              : req.paymentStatus.toLowerCase() == 'rejected'
                              ? Icons.cancel_rounded
                              : Icons.payment_rounded,
                          'Payment Status',
                          req.paymentStatus,
                          color: _paymentStatusColor(req.paymentStatus),
                        ),
                        _buildDetailRow(
                          Icons.calendar_today_rounded,
                          'Date Requested',
                          DateFormat(
                            'MMM d, yyyy • h:mm a',
                          ).format(req.createdAt.toLocal()),
                        ),
                        const SizedBox(height: 8),
                        _buildTrackingTimeline(req),
                        const SizedBox(height: 20),
                        if (req.paymentSubmittedAt != null)
                          _buildInformationCard(
                            title: 'Payment Receipt Submitted',
                            icon: Icons.receipt_long_rounded,
                            description:
                                'Your payment receipt was submitted on '
                                '${DateFormat('MMM d, yyyy • h:mm a').format(req.paymentSubmittedAt!.toLocal())}.',
                          ),
                        if ((req.notes ?? '').trim().isNotEmpty)
                          _buildInformationCard(
                            title: 'Registrar Remarks',
                            icon: Icons.comment_rounded,
                            description: req.notes!.trim(),
                          ),
                        if ((req.releasedNotes ?? '').trim().isNotEmpty)
                          _buildInformationCard(
                            title: 'Released Document Notes',
                            icon: Icons.description_rounded,
                            description: req.releasedNotes!.trim(),
                          ),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade50,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.grey.shade200),
                          ),
                          child: RequirementsSection(
                            requestId: req.id,
                            isRegistrar: false,
                          ),
                        ),
                        const SizedBox(height: 16),

                        // PASS THE EXACT SELECTED REQUEST TO PAYMENT SCREEN
                        if (_canSubmitPayment(req))
                          SizedBox(
                            width: double.infinity,
                            height: 52,
                            child: ElevatedButton.icon(
                              onPressed: () {
                                Navigator.pop(sheetContext);

                                context.push(AppRoutes.payments, extra: req);
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _brandGreen,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              icon: const Icon(Icons.payment_rounded),
                              label: Text(
                                'Pay Now',
                                style: GoogleFonts.poppins(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(height: 20),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  // =====================================================
  // REAL-TIME REQUEST TRACKING
  // =====================================================

  Widget _buildTrackingTimeline(DocumentRequest req) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.local_shipping_rounded,
                color: _brandGreen,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Request Tracking',
                  style: GoogleFonts.poppins(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: _brandGreenDark,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(
                        color: Colors.green,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'LIVE',
                      style: GoogleFonts.poppins(
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                        color: Colors.green.shade800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Track the progress of your document request. '
            'Updates appear automatically when the Registrar changes its status.',
            style: GoogleFonts.poppins(
              fontSize: 11,
              color: Colors.grey.shade600,
            ),
          ),
          const SizedBox(height: 20),
          StreamBuilder<List<Map<String, dynamic>>>(
            stream: _repository.streamRequestTracking(req.id),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return _buildTrackingError();
              }

              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: CircularProgressIndicator(color: _brandGreen),
                  ),
                );
              }

              final events = snapshot.data ?? [];

              if (events.isEmpty) {
                return _buildNoTrackingHistory(req);
              }

              return Column(
                children: [
                  ...List.generate(events.length, (index) {
                    final event = events[index];

                    return _buildTrackingEvent(
                      event,
                      isLast: index == events.length - 1,
                    );
                  }),
                  const SizedBox(height: 8),
                  Text(
                    'Tracking history is synchronized with the Registrar updates.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.poppins(
                      fontSize: 10,
                      color: Colors.grey.shade500,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  // =====================================================
  // TRACKING EVENT ITEM
  // =====================================================

  Widget _buildTrackingEvent(
    Map<String, dynamic> event, {
    required bool isLast,
  }) {
    final title = (event['title'] ?? 'Request Updated').toString();
    final description = (event['description'] ?? '').toString().trim();
    final status = (event['status'] ?? '').toString();
    final createdAt = _parseTrackingDate(event['created_at']);
    final color = _trackingEventColor(status);
    final icon = _trackingEventIcon(status);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 34,
            child: Column(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: color.withValues(alpha: 0.4),
                      width: 1.3,
                    ),
                  ),
                  child: Icon(icon, color: color, size: 17),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: Colors.grey.shade200,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 4 : 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: _brandGreenDark,
                    ),
                  ),
                  if (description.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      description,
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                  if (createdAt != null) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(
                          Icons.access_time_rounded,
                          size: 12,
                          color: Colors.grey.shade500,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          DateFormat(
                            'MMM d, yyyy • h:mm a',
                          ).format(createdAt.toLocal()),
                          style: GoogleFonts.poppins(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // =====================================================
  // TRACKING DATE PARSER
  // =====================================================

  DateTime? _parseTrackingDate(dynamic value) {
    if (value == null) return null;

    try {
      return DateTime.parse(value.toString());
    } catch (_) {
      return null;
    }
  }

  // =====================================================
  // TRACKING EVENT COLORS
  // =====================================================

  Color _trackingEventColor(String status) {
    switch (status.toLowerCase().trim()) {
      case 'pending':
        return Colors.orange;
      case 'processing':
        return Colors.blue;
      case 'ready for pickup':
      case 'ready for release':
        return Colors.deepPurple;
      case 'completed':
        return Colors.green;
      case 'rejected':
        return Colors.red;
      default:
        return _brandGreen;
    }
  }

  // =====================================================
  // TRACKING EVENT ICONS
  // =====================================================

  IconData _trackingEventIcon(String status) {
    switch (status.toLowerCase().trim()) {
      case 'pending':
        return Icons.receipt_long_rounded;
      case 'processing':
        return Icons.autorenew_rounded;
      case 'ready for pickup':
      case 'ready for release':
        return Icons.inventory_2_rounded;
      case 'completed':
        return Icons.check_circle_rounded;
      case 'rejected':
        return Icons.cancel_rounded;
      default:
        return Icons.update_rounded;
    }
  }

  // =====================================================
  // NO TRACKING HISTORY
  // =====================================================

  Widget _buildNoTrackingHistory(DocumentRequest req) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        children: [
          Icon(
            Icons.hourglass_empty_rounded,
            size: 36,
            color: Colors.grey.shade500,
          ),
          const SizedBox(height: 10),
          Text(
            'No tracking updates yet',
            style: GoogleFonts.poppins(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: _brandGreenDark,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            'Your request is currently ${req.status}. '
            'Tracking updates will appear here when the Registrar updates your request.',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(
              fontSize: 11,
              color: Colors.grey.shade600,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Request submitted: ${DateFormat('MMM d, yyyy • h:mm a').format(req.createdAt.toLocal())}',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(
              fontSize: 10,
              color: Colors.grey.shade500,
            ),
          ),
        ],
      ),
    );
  }

  // =====================================================
  // TRACKING ERROR
  // =====================================================

  Widget _buildTrackingError() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.orange.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.orange.shade200),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.wifi_off_rounded, color: Colors.orange),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Unable to load live tracking updates. '
              'Please check your connection or try again later.',
              style: GoogleFonts.poppins(
                fontSize: 11,
                color: Colors.orange.shade900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // =====================================================
  // PAYMENT STATUS COLOR
  // =====================================================

  Color _paymentStatusColor(String status) {
    switch (status.toLowerCase().trim()) {
      case 'paid':
        return Colors.green;
      case 'pending verification':
        return Colors.orange;
      case 'rejected':
        return Colors.red;
      case 'unpaid':
        return Colors.grey;
      default:
        return Colors.blueGrey;
    }
  }

  // =====================================================
  // CHECK WHETHER PAYMENT CAN BE SUBMITTED
  // =====================================================

  bool _canSubmitPayment(DocumentRequest req) {
    final paymentStatus = req.paymentStatus.toLowerCase().trim();

    return !req.isPaid &&
        (paymentStatus == 'unpaid' || paymentStatus == 'rejected');
  }

  // =====================================================
  // INFORMATION CARD
  // =====================================================

  Widget _buildInformationCard({
    required String title,
    required IconData icon,
    required String description,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: _brandGreen, size: 21),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: _brandGreenDark,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  description,
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: Colors.grey.shade700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // =====================================================
  // DETAIL ROW
  // =====================================================

  Widget _buildDetailRow(
    IconData icon,
    String label,
    String value, {
    Color? color,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: color ?? _brandGreen),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: Colors.grey[600],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: color ?? Colors.black87,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
