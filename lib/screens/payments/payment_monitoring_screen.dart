import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../models/document_request.dart';
import '../../repositories/document_request_repository.dart';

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

  static const Color primaryGreen = Color(0xFF176B3A);
  static const Color backgroundColor = Color(0xFFF5F8F6);

  @override
  void initState() {
    super.initState();
    _loadPayments();

    _searchController.addListener(() {
      setState(() {
        _currentPage = 0;
      });
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadPayments() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }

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

  String _normalize(String value) {
    return value.trim().toLowerCase();
  }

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

  DateTime _paymentDate(DocumentRequest request) {
    return request.paymentSubmittedAt ?? request.createdAt;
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

    final end = (start + _pageSize).clamp(0, _filteredRequests.length);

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
        return Colors.grey;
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

  Widget _buildSummaryCard({
    required String title,
    required int count,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      width: 175,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 21),
              const Spacer(),
              Text(
                count.toString(),
                style: const TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            title,
            style: TextStyle(
              color: Colors.grey.shade700,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummarySection() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _buildSummaryCard(
            title: 'Total Requests',
            count: _requests.length,
            icon: Icons.receipt_long_outlined,
            color: primaryGreen,
          ),
          const SizedBox(width: 12),
          _buildSummaryCard(
            title: 'Paid',
            count: _countByPaymentStatus('Paid'),
            icon: Icons.check_circle_outline,
            color: Colors.green,
          ),
          const SizedBox(width: 12),
          _buildSummaryCard(
            title: 'Pending Verification',
            count: _countByPaymentStatus('Pending Verification'),
            icon: Icons.hourglass_top,
            color: Colors.orange,
          ),
          const SizedBox(width: 12),
          _buildSummaryCard(
            title: 'Unpaid',
            count: _countByPaymentStatus('Unpaid'),
            icon: Icons.money_off_outlined,
            color: Colors.blueGrey,
          ),
          const SizedBox(width: 12),
          _buildSummaryCard(
            title: 'Rejected',
            count: _countByPaymentStatus('Rejected'),
            icon: Icons.cancel_outlined,
            color: Colors.red,
          ),
        ],
      ),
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
              selectedColor: primaryGreen.withValues(alpha: 0.13),
              checkmarkColor: primaryGreen,
              labelStyle: TextStyle(
                color: selected ? primaryGreen : Colors.grey.shade700,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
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

  Widget _buildSearchAndSort() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final search = TextField(
          controller: _searchController,
          decoration: InputDecoration(
            hintText: 'Search student, ID, or request number...',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _searchController.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: _searchController.clear,
                  ),
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: Colors.grey.shade300),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: Colors.grey.shade300),
            ),
          ),
        );

        final sort = DropdownButtonFormField<String>(
          value: _selectedSort,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: 'Sort by',
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
          items: _sortOptions.map((option) {
            return DropdownMenuItem(
              value: option,
              child: Text(option, overflow: TextOverflow.ellipsis),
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

        if (constraints.maxWidth < 650) {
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

  Widget _buildRequestCard(DocumentRequest request) {
    final pending = request.isPaymentPending;
    final hasReceipt = request.hasPaymentReceipt;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      request.studentName,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Request #${request.requestNumber}',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
              _buildStatusBadge(request.paymentStatus),
            ],
          ),
          const Divider(height: 24),
          _infoRow('Student ID', request.studentId ?? 'Not available'),
          _infoRow('Document', request.documentName),
          _infoRow('Payment Method', request.paymentMethod ?? 'Not specified'),
          _infoRow('Reference', request.paymentReference ?? 'Not provided'),
          _infoRow('Amount', _currency(request.totalAmount)),
          _infoRow('Submitted', _formatDate(request.paymentSubmittedAt)),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (hasReceipt)
                OutlinedButton.icon(
                  onPressed: () => _viewReceipt(request),
                  icon: const Icon(Icons.receipt_long_outlined, size: 17),
                  label: const Text('View Receipt'),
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
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                  icon: const Icon(Icons.close, size: 17),
                  label: const Text('Reject'),
                ),
              ],
            ],
          ),
          if (!hasReceipt)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'No receipt uploaded.',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
            ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 115,
            child: Text(
              label,
              style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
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
                    Flexible(
                      child: InteractiveViewer(
                        child: Image.network(
                          url,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) {
                            return const Padding(
                              padding: EdgeInsets.all(20),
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
    final end = ((_currentPage + 1) * _pageSize).clamp(0, total);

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
                ? () {
                    setState(() => _currentPage--);
                  }
                : null,
            icon: const Icon(Icons.chevron_left),
          ),
          Text('${_currentPage + 1} / $_totalPages'),
          IconButton(
            onPressed: _currentPage < _totalPages - 1
                ? () {
                    setState(() => _currentPage++);
                  }
                : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }

  Widget _buildContent() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: primaryGreen),
      );
    }

    if (_error != null) {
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

    return RefreshIndicator(
      onRefresh: _loadPayments,
      color: primaryGreen,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _buildSummarySection(),
          const SizedBox(height: 24),
          const Text(
            'Payment Records',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          _buildSearchAndSort(),
          const SizedBox(height: 16),
          _buildFilters(),
          const SizedBox(height: 16),
          if (_filteredRequests.isEmpty)
            Container(
              padding: const EdgeInsets.all(35),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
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
            )
          else ...[
            ..._paginatedRequests.map(_buildRequestCard),
            _buildPagination(),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        title: const Text(
          'Payment Monitoring',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh payments',
            onPressed: _loadPayments,
            icon: const Icon(Icons.refresh),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _buildContent(),
    );
  }
}
