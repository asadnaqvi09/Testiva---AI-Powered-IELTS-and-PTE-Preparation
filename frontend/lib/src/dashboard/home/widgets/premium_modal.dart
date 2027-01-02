import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:frontend/core/services/api_service.dart';
import 'package:frontend/core/services/auth_navigation_helper.dart';
import 'package:frontend/widgets/app_theme.dart';
import 'package:url_launcher/url_launcher.dart';

class _PlanOption {
  final String keyName;
  final String title;
  final String subtitle;
  final String price;

  const _PlanOption({
    required this.keyName,
    required this.title,
    required this.subtitle,
    required this.price,
  });
}

class PremiumModal extends StatefulWidget {
  const PremiumModal({super.key});

  @override
  State<PremiumModal> createState() => _PremiumModalState();
}

class _PremiumModalState extends State<PremiumModal> {
  static const _fallbackPlans = [
    _PlanOption(
      keyName: 'basic_ielts',
      title: 'Basic IELTS',
      subtitle: 'All IELTS premium mocks',
      price: 'Rs 100',
    ),
    _PlanOption(
      keyName: 'basic_pte',
      title: 'Basic PTE',
      subtitle: 'All PTE premium mocks',
      price: 'Rs 100',
    ),
    _PlanOption(
      keyName: 'premium',
      title: 'Premium',
      subtitle: 'IELTS + PTE unlocked',
      price: 'Rs 150',
    ),
  ];

  String _selectedPlan = 'basic_ielts';
  bool _loading = false;
  bool _loadingPlans = true;
  bool _paymentsConfigured = true;
  // Server ne khaali list di = user ke paas dono exams ka access pehle se hai
  bool _allUnlocked = false;
  String? _pendingSessionId;
  String? _error;
  List<_PlanOption> _plans = List.of(_fallbackPlans);

  @override
  void initState() {
    super.initState();
    _loadPlans();
  }

  String _subtitleFor(Map<String, dynamic> plan) {
    final unlocked = plan['unlocked_exam']?.toString().toUpperCase();
    switch (unlocked) {
      case 'IELTS':
        return 'All IELTS premium mocks';
      case 'PTE':
        return 'All PTE premium mocks';
      case 'BOTH':
        return (plan['is_upgrade'] == true)
            ? 'Adds the other exam — pay only the difference'
            : 'IELTS + PTE unlocked';
      default:
        return plan['subscription']?.toString() ?? 'Exam track unlock';
    }
  }

  Future<void> _loadPlans() async {
    try {
      final response = await ApiService.get('/payments/plans');
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200 && body['success'] == true) {
        final configured = body['safepay_configured'];
        if (configured is bool) _paymentsConfigured = configured;

        final raw = body['data'];
        if (raw is List && raw.isEmpty) {
          if (mounted) {
            setState(() {
              _plans = [];
              _allUnlocked = true;
              _loadingPlans = false;
            });
          }
          return;
        }
        if (raw is List && raw.isNotEmpty) {
          final parsed = <_PlanOption>[];
          for (final item in raw) {
            if (item is! Map) continue;
            final map = Map<String, dynamic>.from(item);
            final key = map['plan']?.toString();
            if (key == null || key.isEmpty) continue;
            parsed.add(
              _PlanOption(
                keyName: key,
                title: map['label']?.toString() ?? key,
                subtitle: _subtitleFor(map),
                price: map['price_label']?.toString() ?? '',
              ),
            );
          }
          if (parsed.isNotEmpty && mounted) {
            setState(() {
              _plans = parsed;
              _selectedPlan = parsed.first.keyName;
              _loadingPlans = false;
              if (!_paymentsConfigured) {
                _error = 'Payments are not available right now.';
              }
            });
            return;
          }
        }
      }
    } catch (_) {
      // Keep hardcoded fallbacks.
    }
    if (mounted) {
      setState(() {
        _loadingPlans = false;
        if (!_paymentsConfigured) {
          _error = 'Payments are not available right now.';
        }
      });
    }
  }

  Future<void> _startCheckout() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await ApiService.post('/payments/checkout', {
        'plan': _selectedPlan,
      });
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode != 200 || body['success'] != true) {
        setState(() {
          _error = body['message']?.toString() ??
              'Unable to start checkout. Please try again.';
          _paymentsConfigured = response.statusCode != 503;
        });
        return;
      }
      final url = body['data']?['url']?.toString();
      final sessionId = body['data']?['sessionId']?.toString();
      if (url == null || url.isEmpty) {
        setState(() => _error = 'Checkout URL missing from server');
        return;
      }
      _pendingSessionId = sessionId;
      final uri = Uri.parse(url);
      final launched =
          await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched) {
        setState(() => _error = 'Could not open the payment page');
        return;
      }
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Complete payment'),
          content: const Text(
            'Finish checkout in the browser, then tap “I’ve paid” to unlock your track.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
            FilledButton(
              onPressed: () async {
                Navigator.pop(ctx);
                if (sessionId != null) {
                  await _confirmSession(sessionId);
                }
              },
              child: const Text("I've paid"),
            ),
          ],
        ),
      );
    } catch (e) {
      setState(() => _error = 'Payment error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _confirmSession(String sessionId) async {
    setState(() => _loading = true);
    try {
      final response =
          await ApiService.get(
        '/payments/confirm?session_id=${Uri.encodeQueryComponent(sessionId)}',
      );
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200 && body['success'] == true) {
        final userMap = body['user'] is Map
            ? Map<String, dynamic>.from(body['user'] as Map)
            : (body['data'] is Map && (body['data'] as Map)['user'] is Map)
                ? Map<String, dynamic>.from(
                    (body['data'] as Map)['user'] as Map)
                : <String, dynamic>{};
        if (userMap.isNotEmpty) {
          AuthNavigationHelper.syncUserNotifier(userMap);
        } else {
          await AuthNavigationHelper.refreshEntitlements();
        }
        if (!mounted) return;
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Payment confirmed — your exam track is unlocked!'),
            backgroundColor: Colors.green,
          ),
        );
      } else {
        setState(() {
          _error = body['message']?.toString() ??
              'Payment not confirmed yet. Try again in a moment.';
        });
      }
    } catch (e) {
      setState(() => _error = 'Confirm failed: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.82,
      decoration: BoxDecoration(
        color: AppTheme.dialogBg(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
      ),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.shade400,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Unlock your exam track',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: AppTheme.primaryText(context),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'One-time payment for IELTS, PTE, or both. No subscription or auto-renewal.',
            style: TextStyle(color: AppTheme.secondaryText(context)),
          ),
          const SizedBox(height: 6),
          Text(
            'Refund policy: full refund within 15 days of payment, half refund within 90 days. Request it by email with your Reference ID (see Profile > Payment History).',
            style: TextStyle(
              fontSize: 12,
              color: AppTheme.secondaryText(context),
            ),
          ),
          const SizedBox(height: 20),
          if (_loadingPlans)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_allUnlocked)
            _allUnlockedCard()
          else
            ...[
              for (var i = 0; i < _plans.length; i++) ...[
                if (i > 0) const SizedBox(height: 12),
                _planTile(_plans[i]),
              ],
            ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!,
                style: const TextStyle(color: Colors.red, fontSize: 13)),
          ],
          if (_pendingSessionId != null && !_loading) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => _confirmSession(_pendingSessionId!),
              child: const Text("I've paid — confirm again"),
            ),
          ],
          const Spacer(),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              onPressed: _loading || _loadingPlans || _allUnlocked || !_paymentsConfigured
                  ? null
                  : _startCheckout,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF007BFF),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: _loading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text(
                      'Continue to payment',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _allUnlockedCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.green.shade300),
        color: Colors.green.withValues(alpha: 0.08),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle, color: Colors.green),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'You already have full access to your exams. No payment needed.',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppTheme.primaryText(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _planTile(_PlanOption plan) {
    final selected = _selectedPlan == plan.keyName;
    return InkWell(
      onTap: () => setState(() => _selectedPlan = plan.keyName),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? const Color(0xFF007BFF) : Colors.grey.shade300,
            width: selected ? 2 : 1,
          ),
          color: selected
              ? const Color(0xFF007BFF).withValues(alpha: 0.06)
              : AppTheme.inputFill(context),
        ),
        child: Row(
          children: [
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: selected ? const Color(0xFF007BFF) : Colors.grey,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(plan.title,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppTheme.primaryText(context),
                      )),
                  Text(plan.subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.secondaryText(context),
                      )),
                ],
              ),
            ),
            Text(plan.price,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF007BFF),
                )),
          ],
        ),
      ),
    );
  }
}
