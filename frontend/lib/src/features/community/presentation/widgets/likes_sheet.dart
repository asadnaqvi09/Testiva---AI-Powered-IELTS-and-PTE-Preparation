import 'dart:convert';
import 'package:flutter/material.dart';
import '../../../../../core/services/api_service.dart';
import '../../../../../widgets/app_theme.dart';

/// Bottom sheet listing who liked a post or a comment.
/// [endpoint] is e.g. /community/post/<id>/likes or /community/comments/<id>/likes.
Future<void> showLikesSheet(
  BuildContext context, {
  required String endpoint,
  String title = 'Likes',
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _LikesSheet(endpoint: endpoint, title: title),
  );
}

class _LikesSheet extends StatefulWidget {
  final String endpoint;
  final String title;
  const _LikesSheet({required this.endpoint, required this.title});

  @override
  State<_LikesSheet> createState() => _LikesSheetState();
}

class _LikesSheetState extends State<_LikesSheet> {
  final ScrollController _scroll = ScrollController();
  final List<Map<String, dynamic>> _users = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _error = false;
  int _page = 1;
  int _total = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.hasClients &&
          _scroll.position.pixels >= _scroll.position.maxScrollExtent - 120) {
        _load(more: true);
      }
    });
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    if (more) {
      if (_loadingMore || !_hasMore) return;
      setState(() => _loadingMore = true);
    } else {
      setState(() {
        _loading = true;
        _error = false;
      });
    }
    final nextPage = more ? _page + 1 : 1;
    try {
      final response = await ApiService.get('${widget.endpoint}?page=$nextPage');
      final body = jsonDecode(response.body);
      if (response.statusCode == 200 && body is Map && body['success'] == true) {
        final list = (body['data'] as List? ?? [])
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
        final meta = body['meta'];
        final pages = meta is Map
            ? ((meta['totalPages'] ?? meta['pages'] ?? meta['total_pages']) as num?)?.toInt() ?? nextPage
            : nextPage;
        final total = meta is Map ? (meta['total'] as num?)?.toInt() : null;
        if (!mounted) return;
        setState(() {
          if (!more) _users.clear();
          final known = _users.map((u) => u['id']?.toString()).toSet();
          _users.addAll(list.where((u) => !known.contains(u['id']?.toString())));
          _page = nextPage;
          _hasMore = nextPage < pages;
          _total = total ?? _users.length;
          _loading = false;
          _loadingMore = false;
        });
        return;
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _error = !more;
      _loading = false;
      _loadingMore = false;
    });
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
            Text('Could not load likes', style: TextStyle(color: AppTheme.secondaryText(context))),
            const SizedBox(height: 8),
            TextButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }
    if (_users.isEmpty) {
      return Center(
        child: Text('No likes yet', style: TextStyle(color: AppTheme.secondaryText(context))),
      );
    }
    return ListView.builder(
      controller: _scroll,
      itemCount: _users.length + (_loadingMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= _users.length) {
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final user = _users[index];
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
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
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
            _loading ? widget.title : '${widget.title} ($_total)',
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
