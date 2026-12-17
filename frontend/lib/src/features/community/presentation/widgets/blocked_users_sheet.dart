import 'dart:convert';
import 'package:flutter/material.dart';
import '../../../../../core/services/api_service.dart';
import '../../../../../widgets/app_theme.dart';

/// Bottom sheet listing the users the current user blocked, with an Unblock button.
Future<void> showBlockedUsersSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _BlockedUsersSheet(),
  );
}

class _BlockedUsersSheet extends StatefulWidget {
  const _BlockedUsersSheet();

  @override
  State<_BlockedUsersSheet> createState() => _BlockedUsersSheetState();
}

class _BlockedUsersSheetState extends State<_BlockedUsersSheet> {
  List<Map<String, dynamic>> _users = [];
  final Set<String> _busyIds = {};
  bool _loading = true;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = false;
    });
    try {
      final response = await ApiService.get('/community/blocked');
      final body = jsonDecode(response.body);
      if (response.statusCode == 200 && body is Map && body['success'] == true) {
        final list = (body['data'] as List? ?? [])
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
        if (!mounted) return;
        setState(() {
          _users = list;
          _loading = false;
        });
        return;
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = true;
    });
  }

  Future<void> _unblock(String id) async {
    if (_busyIds.contains(id)) return;
    setState(() => _busyIds.add(id));
    try {
      final response = await ApiService.delete('/community/block/$id');
      if (response.statusCode == 200) {
        if (!mounted) return;
        setState(() => _users.removeWhere((u) => u['id']?.toString() == id));
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not unblock user'), backgroundColor: Colors.red),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Connection error'), backgroundColor: Colors.red),
        );
      }
    }
    if (mounted) setState(() => _busyIds.remove(id));
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts[0].isEmpty) return 'U';
    if (parts.length > 1 && parts[1].isNotEmpty) {
      return (parts[0][0] + parts[1][0]).toUpperCase();
    }
    return parts[0][0].toUpperCase();
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: Color(0xFF007BFF)));
    }
    if (_error) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Could not load blocked users', style: TextStyle(color: AppTheme.secondaryText(context))),
            const SizedBox(height: 8),
            TextButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }
    if (_users.isEmpty) {
      return Center(
        child: Text("You haven't blocked anyone", style: TextStyle(color: AppTheme.secondaryText(context))),
      );
    }
    return ListView.builder(
      itemCount: _users.length,
      itemBuilder: (context, index) {
        final user = _users[index];
        final id = user['id']?.toString() ?? '';
        final name = user['full_name']?.toString() ?? 'User';
        final avatar = user['avatar_url']?.toString();
        final hasAvatar = avatar != null && avatar.isNotEmpty;
        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(
            radius: 18,
            backgroundColor: const Color(0xFF007BFF),
            backgroundImage: hasAvatar ? NetworkImage(avatar) : null,
            child: hasAvatar
                ? null
                : Text(
                    _initials(name),
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                  ),
          ),
          title: Text(
            name,
            style: TextStyle(
              color: AppTheme.primaryText(context),
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
          trailing: TextButton(
            onPressed: _busyIds.contains(id) ? null : () => _unblock(id),
            child: const Text('Unblock'),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.6,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppTheme.borderColor(context),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Blocked users',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: AppTheme.primaryText(context),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }
}
