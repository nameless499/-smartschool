import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../models/document_request.dart';
import '../../repositories/document_request_repository.dart';
import '../../widgets/app_drawer.dart';

class PaymentMonitoringScreen extends StatefulWidget {
  const PaymentMonitoringScreen({super.key});

  @override
  State<PaymentMonitoringScreen> createState() =>
      _PaymentMonitoringScreenState();
}

class _PaymentMonitoringScreenState extends State<PaymentMonitoringScreen> {
  final DocumentRequestRepository _repository = DocumentRequestRepository();
  final TextEditingController _searchController = TextEditingController();

  List<DocumentRequest> _requests = [];

  bool _isLoading = true;
  String? _error;

  String _selectedFilter = 'All';
  String _selectedSort = 'Newest First';

  int _currentPage = 0;
  static const int _pageSize = 15;

  static const Color primaryGreen = Color(0xFF176B3A);
  static const Color backgroundColor = Color(0xFFF5F8F6);

  final List<String> _filters = [
    'All',
    'Paid',
    'Pending Verification',
    'Unpaid',
    'Rejected',
  ];

  final List<String> _sortOptions = [
    'Newest First',
    'Oldest First',
    'Student Name A-Z',
    'Student Name Z-A',
    'Highest Amount',
    'Lowest Amount',
  ];

  @override
  void initState() {
    super.initState();
    _loadPayments();

    _searchController.addListener(() {
      if (!mounted) return;
      setState(() => _currentPage = 0);
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadPayments() async {
    if (!mounted) return;

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final results = await _repository.getAllRequests();

      if (!mounted) return;

      setState(() {
        _requests = results;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  String _normalize(String value) => value.trim().toLowerCase();

  bool _matchesFilter(DocumentRequest request) {
    if (_selectedFilter == 'All') return true;

    return _normalize(request.paymentStatus) == _normalize(_selectedFilter);
  }

  bool _matchesSearch(DocumentRequest request) {
    final query = _normalize(_searchController.text);

    if (query.isEmpty) return true;

    return _normalize(request.studentName).contains(query) ||
        _normalize(request.studentId ?? '').contains(query) ||
        _normalize(request.requestNumber).contains(query) ||
        _normalize(request.documentName).contains(query);
  }

  DateTime _paymentDate(DocumentRequest request) {
    return request.paymentSubmittedAt ?? request.createdAt;
  }

  List<DocumentRequest> get _filteredRequests {
    final results = _requests
        .where(_matchesFilter)
        .where(_matchesSearch)
        .toList();

    switch (_selectedSort) {
      case 'Oldest First':
        results.sort((a, b) => _paymentDate(a).compareTo(_paymentDate(b)));
        break;

      case 'Student Name A-Z':
        results.sort(
          (a, b) => a.studentName.toLowerCase().compareTo(
            b.studentName.toLowerCase(),
          ),
        );
        break;

      case 'Student Name Z-A':
        results.sort(
          (a, b) => b.studentName.toLowerCase().compareTo(
            a.studentName.toLowerCase(),
          ),
        );
        break;

      case 'Highest Amount':
        results.sort((a, b) => b.totalAmount.compareTo(a.totalAmount));
        break;

      case 'Lowest Amount':
        results.sort((a, b) => a.totalAmount.compareTo(b.totalAmount));
        break;

      default:
        results.sort((a, b) => _paymentDate(b).compareTo(_paymentDate(a)));
    }

    return results;
  }

  int _countByPaymentStatus(String status) {
    return _requests.where((request) {
      return _normalize(request.paymentStatus) == _normalize(status);
    }).length;
  }

  int get _totalPages {
    if (_filteredRequests.isEmpty) return 1;
    return (_filteredRequests.length / _pageSize).ceil();
  }

  List<DocumentRequest> get _paginatedRequests {
    final start = _currentPage * _pageSize;

    if (start >= _filteredRequests.length) return [];

    final end = (start + _pageSize).clamp(0, _filteredRequests.length).toInt();

    return _filteredRequests.sublist(start, end);
  }

  String _currency(double amount) {
    return NumberFormat.currency(
      locale: 'en_PH',
      symbol: '₱',
      decimalDigits: 2,
    ).format(amount);
  }

  String _formatDate(DateTime? date) {
    if (date == null) return 'Not submitted';

    return DateFormat('MMM dd, yyyy • hh:mm a').format(date.toLocal());
  }

  Color _statusColor(String status) {
    switch (_normalize(status)) {
      case 'paid':
        return const Color(0xFF16834A);
      case 'pending verification':
        return const Color(0xFFB7791F);
      case 'rejected':
        return const Color(0xFFDC4444);
      default:
        return const Color(0xFF64748B);
    }
  }

  IconData _statusIcon(String status) {
    switch (_normalize(status)) {
      case 'paid':
        return Icons.check_circle_outline;
      case 'pending verification':
        return Icons.hourglass_top_rounded;
      case 'rejected':
        return Icons.cancel_outlined;
      default:
        return Icons.money_off_outlined;
    }
  }

  Widget _sectionTitle(String title, {String? subtitle}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: Color(0xFF1D2939),
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
          ),
        ],
      ],
    );
  }

  Widget _buildSummaryCard({
    required String title,
    required int count,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      width: 185,
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xFFE8EDE9)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              Text(
                count.toString(),
                style: const TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1D2939),
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Colors.grey.shade700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummarySection() {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        _buildSummaryCard(
          title: 'Total Requests',
          count: _requests.length,
          icon: Icons.receipt_long_outlined,
          color: primaryGreen,
        ),
        _buildSummaryCard(
          title: 'Paid',
          count: _countByPaymentStatus('Paid'),
          icon: Icons.check_circle_outline,
          color: Colors.green,
        ),
        _buildSummaryCard(
          title: 'Pending Verification',
          count: _countByPaymentStatus('Pending Verification'),
          icon: Icons.hourglass_top,
          color: Colors.orange,
        ),
        _buildSummaryCard(
          title: 'Unpaid',
          count: _countByPaymentStatus('Unpaid'),
          icon: Icons.money_off_outlined,
          color: Colors.blueGrey,
        ),
        _buildSummaryCard(
          title: 'Rejected',
          count: _countByPaymentStatus('Rejected'),
          icon: Icons.cancel_outlined,
          color: Colors.red,
        ),
      ],
    );
  }

  Widget _buildSearchAndSort() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final search = TextField(
          controller: _searchController,
          decoration: InputDecoration(
            hintText: 'Search student, ID, request number...',
            prefixIcon: const Icon(Icons.search, size: 20),
            suffixIcon: _searchController.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: _searchController.clear,
                  ),
            filled: true,
            fillColor: const Color(0xFFF9FBF9),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 13,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: Colors.grey.shade300),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: Colors.grey.shade300),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: primaryGreen),
            ),
          ),
        );

        final sort = DropdownButtonFormField<String>(
          initialValue: _selectedSort,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: 'Sort records',
            filled: true,
            fillColor: const Color(0xFFF9FBF9),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
          items: _sortOptions.map((option) {
            return DropdownMenuItem(
              value: option,
              child: Text(
                option,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13),
              ),
            );
          }).toList(),
          onChanged: (value) {
            if (value == null) return;

            setState(() {
              _selectedSort = value;
              _currentPage = 0;
            });
          },
        );

        if (constraints.maxWidth < 600) {
          return Column(children: [search, const SizedBox(height: 12), sort]);
        }

        return Row(
          children: [
            Expanded(flex: 3, child: search),
            const SizedBox(width: 12),
            Expanded(flex: 2, child: sort),
          ],
        );
      },
    );
  }

  Widget _buildFilters() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: _filters.map((filter) {
          final selected = _selectedFilter == filter;

          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(filter),
              selected: selected,
              selectedColor: primaryGreen.withValues(alpha: 0.12),
              backgroundColor: Colors.white,
              checkmarkColor: primaryGreen,
              side: BorderSide(
                color: selected ? primaryGreen : Colors.grey.shade300,
              ),
              labelStyle: TextStyle(
                color: selected ? primaryGreen : Colors.grey.shade700,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                fontSize: 12,
              ),
              onSelected: (_) {
                setState(() {
                  _selectedFilter = filter;
                  _currentPage = 0;
                });
              },
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildStatusBadge(String status) {
    final color = _statusColor(status);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(_statusIcon(status), size: 14, color: color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              status,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoItem(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 115,
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF344054),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRequestCard(DocumentRequest request) {
    final pending = request.isPaymentPending;
    final hasReceipt = request.hasPaymentReceipt;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xFFE8EDE9)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: primaryGreen.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.person_outline, color: primaryGreen),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      request.studentName,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1D2939),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Request #${request.requestNumber}',
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(child: _buildStatusBadge(request.paymentStatus)),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 15),
            child: Divider(height: 1),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth > 550;

              final details = [
                _buildInfoItem(
                  'Student ID',
                  request.studentId ?? 'Not available',
                ),
                _buildInfoItem('Document', request.documentName),
                _buildInfoItem(
                  'Payment Method',
                  request.paymentMethod ?? 'Not specified',
                ),
                _buildInfoItem(
                  'Reference',
                  request.paymentReference ?? 'Not provided',
                ),
                _buildInfoItem('Amount', _currency(request.totalAmount)),
                _buildInfoItem(
                  'Submitted',
                  _formatDate(request.paymentSubmittedAt),
                ),
              ];

              if (!isWide) {
                return Column(children: details);
              }

              return GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                childAspectRatio: 6.5,
                crossAxisSpacing: 16,
                children: details,
              );
            },
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (hasReceipt)
                OutlinedButton.icon(
                  onPressed: () => _viewReceipt(request),
                  icon: const Icon(Icons.receipt_long_outlined, size: 17),
                  label: const Text('View Receipt'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: primaryGreen,
                    side: const BorderSide(color: primaryGreen),
                  ),
                ),
              if (pending) ...[
                FilledButton.icon(
                  onPressed: () => _confirmReview(request, approved: true),
                  style: FilledButton.styleFrom(backgroundColor: primaryGreen),
                  icon: const Icon(Icons.check, size: 17),
                  label: const Text('Verify Payment'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _confirmReview(request, approved: false),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.red,
                    side: const BorderSide(color: Colors.red),
                  ),
                  icon: const Icon(Icons.close, size: 17),
                  label: const Text('Reject'),
                ),
              ],
            ],
          ),
          if (!hasReceipt)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                'No receipt uploaded.',
                style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _viewReceipt(DocumentRequest request) async {
    final path = request.paymentReceiptPath;

    if (path == null || path.isEmpty) return;

    try {
      final url = await _repository.getPaymentReceiptUrl(path);

      if (!mounted) return;

      final extension = (request.paymentReceiptName ?? path)
          .split('.')
          .last
          .toLowerCase();

      final isImage = ['jpg', 'jpeg', 'png', 'webp'].contains(extension);

      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          return Dialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 650),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Payment Receipt',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(dialogContext),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (isImage)
                      SizedBox(
                        height: 420,
                        child: InteractiveViewer(
                          child: Image.network(
                            url,
                            fit: BoxFit.contain,
                            errorBuilder: (context, error, stackTrace) {
                              return const Center(
                                child: Text('Unable to display receipt image.'),
                              );
                            },
                          ),
                        ),
                      )
                    else
                      Column(
                        children: [
                          const Icon(
                            Icons.picture_as_pdf,
                            size: 55,
                            color: Colors.red,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            request.paymentReceiptName ?? 'Receipt PDF',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'PDF receipt link:',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                          SelectableText(url),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: url));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Receipt link copied.'),
                                ),
                              );
                            },
                            icon: const Icon(Icons.copy),
                            label: const Text('Copy receipt link'),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Unable to open receipt: $e')));
    }
  }

  Future<void> _confirmReview(
    DocumentRequest request, {
    required bool approved,
  }) async {
    final action = approved ? 'verify' : 'reject';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          title: Text(approved ? 'Verify Payment?' : 'Reject Payment?'),
          content: Text(
            approved
                ? 'Confirm that you have checked the receipt for ${request.studentName} and want to mark this payment as Paid?'
                : 'Are you sure you want to reject the submitted payment of ${_currency(request.totalAmount)}?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: FilledButton.styleFrom(
                backgroundColor: approved ? primaryGreen : Colors.red,
              ),
              child: Text(approved ? 'Verify Payment' : 'Reject Payment'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    try {
      await _repository.reviewPayment(request.id, approved: approved);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            approved
                ? 'Payment successfully verified.'
                : 'Payment successfully rejected.',
          ),
          backgroundColor: approved ? primaryGreen : Colors.red,
        ),
      );

      await _loadPayments();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to $action payment: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Widget _buildPagination() {
    final total = _filteredRequests.length;

    if (total <= _pageSize) return const SizedBox.shrink();

    final start = (_currentPage * _pageSize) + 1;
    final end = ((_currentPage + 1) * _pageSize).clamp(0, total).toInt();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Showing $start-$end of $total records',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
            ),
          ),
          IconButton(
            onPressed: _currentPage > 0
                ? () => setState(() => _currentPage--)
                : null,
            icon: const Icon(Icons.chevron_left),
          ),
          Text(
            '${_currentPage + 1} / $_totalPages',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          IconButton(
            onPressed: _currentPage < _totalPages - 1
                ? () => setState(() => _currentPage++)
                : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(35),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xFFE8EDE9)),
      ),
      child: Column(
        children: [
          Icon(
            Icons.receipt_long_outlined,
            size: 45,
            color: Colors.grey.shade400,
          ),
          const SizedBox(height: 12),
          const Text(
            'No payment records found',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 5),
          Text(
            'Try changing your search or filter.',
            style: TextStyle(color: Colors.grey.shade600),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 45, color: Colors.red),
            const SizedBox(height: 12),
            const Text(
              'Unable to load payment records',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(_error!, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _loadPayments,
              icon: const Icon(Icons.refresh),
              label: const Text('Try Again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: primaryGreen),
      );
    }

    if (_error != null) return _buildErrorState();

    return RefreshIndicator(
      onRefresh: _loadPayments,
      color: primaryGreen,
      child: ListView(
        padding: const EdgeInsets.all(22),
        children: [
          const Text(
            'Payment Overview',
            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1D2939),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            'Monitor student payments and verify submitted receipts.',
            style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
          ),
          const SizedBox(height: 22),
          _buildSummarySection(),
          const SizedBox(height: 28),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: const Color(0xFFE8EDE9)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sectionTitle(
                  'Payment Records',
                  subtitle:
                      'Search, filter, sort, and review student payments.',
                ),
                const SizedBox(height: 18),
                _buildSearchAndSort(),
                const SizedBox(height: 14),
                _buildFilters(),
                const SizedBox(height: 16),
                if (_filteredRequests.isEmpty)
                  _buildEmptyState()
                else ...[
                  ..._paginatedRequests.map(_buildRequestCard),
                  _buildPagination(),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 1000;

        return Scaffold(
          backgroundColor: backgroundColor,

          // Mobile sidebar
          drawer: isDesktop ? null : const AppDrawer(),

          appBar: AppBar(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.white,
            elevation: 0,
            title: const Text(
              'Payment Monitoring',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 17,
                color: Color(0xFF1D2939),
              ),
            ),
            actions: [
              IconButton(
                tooltip: 'Refresh payments',
                onPressed: _loadPayments,
                icon: const Icon(Icons.refresh, color: primaryGreen),
              ),
              const SizedBox(width: 8),
            ],
          ),

          // Desktop sidebar and content
          body: isDesktop
              ? Row(
                  children: [
                    const AppDrawer(sidebarMode: true),
                    Expanded(child: _buildContent()),
                  ],
                )
              : _buildContent(),
        );
      },
    );
  }
}
