import 'dart:convert';
import 'package:flutter/material.dart';
import '../../../../core/services/api_service.dart';
import '../../../../data/models/community_post_model.dart';
import '../../../../widgets/app_header.dart';
import '../../../../widgets/app_theme.dart';
import 'widgets/moderation_dialogs.dart';

/// Admin queue of flagged community posts: restore a post or delete it with a reason.
class FlaggedPostsScreen extends StatefulWidget {
  const FlaggedPostsScreen({super.key});

  @override
  State<FlaggedPostsScreen> createState() => _FlaggedPostsScreenState();
}

class _FlaggedItem {
  final CommunityPostModel post;
  final String? reason;
  final String? flaggedBy;
  _FlaggedItem(this.post, this.reason, this.flaggedBy);
}

class _FlaggedPostsScreenState extends State<FlaggedPostsScreen> {
  final List<_FlaggedItem> _items = [];
  final Set<String> _busyIds = {};
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _error = false;
  int _page = 1;

  @override
  void initState() {
    super.initState();
    _load();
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
      final response = await ApiService.get('/community/admin/posts?filter=flagged&page=$nextPage');
      final body = jsonDecode(response.body);
      if (response.statusCode == 200 && body is Map && body['success'] == true) {
        final list = (body['data'] as List? ?? []).whereType<Map>().map((raw) {
          final json = Map<String, dynamic>.from(raw);
          return _FlaggedItem(
            CommunityPostModel.fromJson(json),
            json['flag_reason']?.toString(),
            json['flagged_by']?.toString(),
          );
        }).toList();
        final meta = body['meta'];
        final totalPages = meta is Map
            ? ((meta['totalPages'] ?? meta['pages'] ?? meta['total_pages']) as num?)?.toInt() ?? nextPage
            : nextPage;
        if (!mounted) return;
        setState(() {
          if (!more) _items.clear();
          final known = _items.map((i) => i.post.id).toSet();
          _items.addAll(list.where((i) => !known.contains(i.post.id)));
          _page = nextPage;
          _hasMore = nextPage < totalPages;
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

  void _snack(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: error ? Colors.red : null),
    );
  }

  void _removeLocal(String postId) {
    setState(() => _items.removeWhere((i) => i.post.id == postId));
  }

  Future<void> _restore(_FlaggedItem item) async {
    final id = item.post.id;
    if (_busyIds.contains(id)) return;
    setState(() => _busyIds.add(id));
    try {
      final response = await ApiService.post('/community/admin/posts/$id/unflag', {});
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200 && body['success'] == true) {
        _snack('Post restored to the feed');
        _removeLocal(id);
      } else {
        _snack(body['message']?.toString() ?? 'Failed to restore post', error: true);
      }
    } catch (_) {
      _snack('Connection error', error: true);
    } finally {
      if (mounted) setState(() => _busyIds.remove(id));
    }
  }

  Future<void> _delete(_FlaggedItem item) async {
    final id = item.post.id;
    if (_busyIds.contains(id)) return;
    final reason = await showModerationReasonDialog(
      context,
      title: 'Delete this post?',
      message: '${item.post.authorName} will be notified. You can add a reason.',
      actionLabel: 'Delete',
    );
    if (reason == null) return;
    setState(() => _busyIds.add(id));
    try {
      final response = await ApiService.delete(
        '/community/admin/posts/$id',
        body: {'reason': reason},
      );
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200 && body['success'] == true) {
        _snack('Post deleted. The author was notified.');
        _removeLocal(id);
      } else {
        _snack(body['message']?.toString() ?? 'Failed to delete post', error: true);
      }
    } catch (_) {
      _snack('Connection error', error: true);
    } finally {
      if (mounted) setState(() => _busyIds.remove(id));
    }
  }

  String _sourceLabel(String? flaggedBy) {
    switch (flaggedBy) {
      case 'admin':
        return 'Flagged by admin';
      case 'ai':
        return 'Flagged by AI';
      default:
        return 'Flagged automatically';
    }
  }

  Widget _buildItem(_FlaggedItem item) {
    final post = item.post;
    final busy = _busyIds.contains(post.id);
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(16),
        boxShadow: AppTheme.cardShadow(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  post.authorName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primaryText(context),
                  ),
                ),
              ),
              Text(
                '${post.tag} · ${post.timeAgo}',
                style: TextStyle(color: AppTheme.secondaryText(context), fontSize: 11),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            post.title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppTheme.primaryText(context),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            post.content,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: AppTheme.secondaryText(context), fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.orange.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _sourceLabel(item.flaggedBy),
                  style: const TextStyle(
                    color: Color(0xFFEA580C),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (item.reason != null && item.reason!.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    item.reason!,
                    style: TextStyle(color: AppTheme.primaryText(context), fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: busy ? null : () => _restore(item),
                  child: const Text('Restore'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: busy ? null : () => _delete(item),
                  child: busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Delete'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: Color(0xFFEA580C)));
    }
    if (_error) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Could not load flagged posts', style: TextStyle(color: AppTheme.secondaryText(context))),
            const SizedBox(height: 10),
            OutlinedButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }
    if (_items.isEmpty) {
      return ListView(
        children: [
          const SizedBox(height: 120),
          Icon(Icons.verified_outlined, size: 56, color: AppTheme.secondaryText(context)),
          const SizedBox(height: 12),
          Center(
            child: Text(
              'No flagged posts. All clear.',
              style: TextStyle(color: AppTheme.secondaryText(context), fontSize: 15),
            ),
          ),
        ],
      );
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        ..._items.map(_buildItem),
        if (_hasMore)
          Center(
            child: TextButton(
              onPressed: _loadingMore ? null : () => _load(more: true),
              child: _loadingMore
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Load more'),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      body: SafeArea(
        child: Column(
          children: [
            AppHeader(
              showBackButton: true,
              titleWidget: Row(
                children: [
                  const Icon(Icons.flag_outlined, color: Color(0xFFEA580C), size: 24),
                  const SizedBox(width: 8),
                  Text(
                    'Flagged posts',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.primaryText(context),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                color: const Color(0xFFEA580C),
                onRefresh: _load,
                child: _buildBody(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
