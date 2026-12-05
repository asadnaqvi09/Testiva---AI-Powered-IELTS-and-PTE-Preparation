import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:frontend/core/services/api_service.dart';
import 'package:frontend/widgets/app_theme.dart';
import 'package:intl/intl.dart';

/// Student payment / invoice history from `GET /payments/invoices`.
class PaymentHistorySection extends StatefulWidget {
  const PaymentHistorySection({super.key});

  @override
  State<PaymentHistorySection> createState() => _PaymentHistorySectionState();
}

class _PaymentHistorySectionState extends State<PaymentHistorySection> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ApiService.get('/payments/invoices?page=1&limit=10');
      if (res.statusCode != 200) {
        setState(() {
          _loading = false;
          _error = 'Could not load payment history';
        });
        return;
      }
      final body = jsonDecode(res.body);
      if (body['success'] != true) {
        setState(() {
          _loading = false;
          _error = body['message']?.toString() ?? 'No payment history';
        });
        return;
      }
      final data = body['data'];
      final raw = data is Map ? data['items'] : null;
      final list = <Map<String, dynamic>>[];
      if (raw is List) {
        for (final item in raw) {
          if (item is Map) list.add(Map<String, dynamic>.from(item));
        }
      }
      if (!mounted) return;
      setState(() {
        _items = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Offline — payment history unavailable';
      });
    }
  }

  String _formatAmount(Map<String, dynamic> row) {
    final amount = row['amount_total'];
    final currency = (row['currency'] ?? 'pkr').toString().toUpperCase();
    if (amount is num) {
      final major = amount >= 1000 ? amount / 100 : amount;
      return '$currency ${major.toStringAsFixed(0)}';
    }
    return currency;
  }

  String _formatDate(dynamic raw) {
    if (raw == null) return '';
    try {
      final dt = DateTime.parse(raw.toString()).toLocal();
      return DateFormat('dd MMM yyyy').format(dt);
    } catch (_) {
      return raw.toString();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(15),
        boxShadow: AppTheme.cardShadow(context),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Payment History',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primaryText(context),
                  ),
                ),
                const Spacer(),
                if (_loading)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  InkWell(
                    onTap: _load,
                    child: Icon(
                      Icons.refresh,
                      size: 18,
                      color: AppTheme.secondaryText(context),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.secondaryText(context),
                ),
              )
            else if (!_loading && _items.isEmpty)
              Text(
                'No invoices yet. Upgrade from Home to unlock plans.',
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.secondaryText(context),
                ),
              )
            else
              ..._items.map((row) {
                final plan = (row['plan'] ?? row['subscription'] ?? 'Plan')
                    .toString();
                final status = (row['status'] ?? '').toString();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              plan,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.primaryText(context),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _formatDate(row['created_at']),
                              style: TextStyle(
                                fontSize: 11,
                                color: AppTheme.secondaryText(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            _formatAmount(row),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.primaryText(context),
                            ),
                          ),
                          if (status.isNotEmpty)
                            Text(
                              status,
                              style: TextStyle(
                                fontSize: 11,
                                color: AppTheme.secondaryText(context),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}
