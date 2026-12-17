// ignore_for_file: deprecated_member_use

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../../../../../core/services/api_service.dart';
import '../../../../../core/services/user_notifier.dart';
import '../../../../../data/models/community_post_model.dart';
import '../../../../../widgets/app_theme.dart';
import 'comments_bottom_sheet.dart';
import 'likes_sheet.dart';
import 'moderation_dialogs.dart';

class CommunityPostCard extends StatefulWidget {
  final CommunityPostModel post;
  final VoidCallback? onDeleted;
  final ValueChanged<CommunityPostModel>? onUpdated;
  /// Asks the feed to reload (used after pin / unpin so the order is correct).
  final VoidCallback? onRefreshRequested;

  const CommunityPostCard({
    super.key,
    required this.post,
    this.onDeleted,
    this.onUpdated,
    this.onRefreshRequested,
  });

  @override
  State<CommunityPostCard> createState() => _CommunityPostCardState();
}

class _CommunityPostCardState extends State<CommunityPostCard> {
  late bool isLiked;
  late int likeCount;
  late int commentCount;
  bool isBookmarked = false;
  bool _expanded = false;
  bool _busy = false;

  static const _avatarPalette = [
    Color(0xFF007BFF),
    Color(0xFF7C3AED),
    Color(0xFF059669),
    Color(0xFFDB2777),
    Color(0xFFEA580C),
    Color(0xFF0891B2),
  ];

  @override
  void initState() {
    super.initState();
    isLiked = widget.post.likedByMe;
    likeCount = widget.post.likes;
    commentCount = widget.post.comments;
  }

  @override
  void didUpdateWidget(covariant CommunityPostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.post.likedByMe != widget.post.likedByMe ||
        oldWidget.post.likes != widget.post.likes ||
        oldWidget.post.comments != widget.post.comments) {
      setState(() {
        isLiked = widget.post.likedByMe;
        likeCount = widget.post.likes;
        commentCount = widget.post.comments;
      });
    }
  }

  bool get _isOwner {
    final myId = UserNotifier.notifier.value['id']?.toString();
    if (myId == null || myId.isEmpty) return false;
    return myId == widget.post.userId;
  }

  bool get _isAdmin => UserNotifier.notifier.value['role']?.toString() == 'admin';

  String _getInitials(String name) {
    if (name.isEmpty) return 'U';
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length > 1 && parts[0].isNotEmpty && parts[1].isNotEmpty) {
      return (parts[0][0] + parts[1][0]).toUpperCase();
    }
    return parts[0][0].toUpperCase();
  }

  Color _avatarColorFor(String seed) {
    final hash = seed.codeUnits.fold<int>(0, (a, b) => a + b);
    return _avatarPalette[hash % _avatarPalette.length];
  }

  Future<void> _toggleLike() async {
    final previousLiked = isLiked;
    final previousCount = likeCount;
    setState(() {
      if (isLiked) {
        isLiked = false;
        likeCount--;
      } else {
        isLiked = true;
        likeCount++;
      }
    });
    widget.onUpdated?.call(
      widget.post.copyWith(likes: likeCount, likedByMe: isLiked),
    );

    try {
      final response = await ApiService.post('/community/toggle-post-like/${widget.post.id}', {});
      if (response.statusCode != 200) {
        _revertLike(previousLiked, previousCount);
        return;
      }
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (body['success'] != true) {
        _revertLike(previousLiked, previousCount);
        return;
      }
      final data = body['data'];
      if (data is Map) {
        final serverCount = (data['like_count'] as num?)?.toInt();
        final serverLiked = data['liked'] as bool?;
        if (serverCount != null || serverLiked != null) {
          setState(() {
            if (serverCount != null) likeCount = serverCount;
            if (serverLiked != null) isLiked = serverLiked;
          });
          widget.onUpdated?.call(
            widget.post.copyWith(likes: likeCount, likedByMe: isLiked),
          );
        }
      }
    } catch (_) {
      _revertLike(previousLiked, previousCount);
    }
  }

  void _revertLike(bool previousLiked, int previousCount) {
    setState(() {
      isLiked = previousLiked;
      likeCount = previousCount;
    });
    widget.onUpdated?.call(
      widget.post.copyWith(likes: likeCount, likedByMe: isLiked),
    );
  }

  void _onShare() async {
    final String shareText = '${widget.post.title}\n\n${widget.post.content}\n\nShared from Testiva';
    await Share.share(
      shareText,
      subject: 'Testiva Post',
    );
    try {
      await ApiService.post('/community/share-post/${widget.post.id}', {'platform': 'copy_link'});
    } catch (_) {}
  }

  void _showComments() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => CommentsBottomSheet(
        postId: widget.post.id,
        postTitle: widget.post.title,
        onCommentsChanged: (count) {
          if (!mounted) return;
          setState(() => commentCount = count);
          widget.onUpdated?.call(widget.post.copyWith(comments: count));
        },
      ),
    );
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.dialogBg(context),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Delete post?',
          style: TextStyle(color: AppTheme.primaryText(context), fontWeight: FontWeight.w700),
        ),
        content: Text(
          'This cannot be undone.',
          style: TextStyle(color: AppTheme.secondaryText(context)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel', style: TextStyle(color: AppTheme.secondaryText(context))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _deletePost();
  }

  Future<void> _deletePost() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final response = await ApiService.delete('/community/delete-post/${widget.post.id}');
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200 && body['success'] == true) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Post deleted')),
        );
        widget.onDeleted?.call();
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(body['message']?.toString() ?? 'Failed to delete post'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Connection error'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showEditDialog() async {
    final titleController = TextEditingController(text: widget.post.title);
    final contentController = TextEditingController(text: widget.post.content);
    var saving = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                decoration: BoxDecoration(
                  color: AppTheme.cardBg(context),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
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
                    const SizedBox(height: 16),
                    Text(
                      'Edit post',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.primaryText(context),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: titleController,
                      style: TextStyle(color: AppTheme.primaryText(context)),
                      decoration: InputDecoration(
                        hintText: 'Title',
                        hintStyle: TextStyle(color: AppTheme.secondaryText(context)),
                        filled: true,
                        fillColor: AppTheme.inputFill(context),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: contentController,
                      maxLines: 5,
                      style: TextStyle(color: AppTheme.primaryText(context)),
                      decoration: InputDecoration(
                        hintText: 'Content',
                        hintStyle: TextStyle(color: AppTheme.secondaryText(context)),
                        filled: true,
                        fillColor: AppTheme.inputFill(context),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF007BFF),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: saving
                            ? null
                            : () async {
                                final title = titleController.text.trim();
                                final content = contentController.text.trim();
                                if (title.length < 5 || content.length < 10) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Title min 5 chars, content min 10'),
                                      backgroundColor: Colors.orange,
                                    ),
                                  );
                                  return;
                                }
                                setSheetState(() => saving = true);
                                try {
                                  final response = await ApiService.patch(
                                    '/community/update-post/${widget.post.id}',
                                    {'title': title, 'content': content},
                                  );
                                  final body =
                                      jsonDecode(response.body) as Map<String, dynamic>;
                                  if (response.statusCode == 200 && body['success'] == true) {
                                    final moderation = body['moderation'];
                                    final isFlagged = moderation is Map &&
                                        moderation['is_flagged'] == true;
                                    if (ctx.mounted) Navigator.pop(ctx);
                                    if (!mounted) return;
                                    if (isFlagged) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            moderation['message']?.toString() ??
                                                'Updated post is under review',
                                          ),
                                          backgroundColor: Colors.orange.shade800,
                                        ),
                                      );
                                      widget.onDeleted?.call();
                                    } else {
                                      final data = body['data'];
                                      final updated = data is Map
                                          ? CommunityPostModel.fromJson(
                                              Map<String, dynamic>.from(data),
                                            )
                                          : widget.post.copyWith(
                                              title: title,
                                              content: content,
                                            );
                                      widget.onUpdated?.call(updated);
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(content: Text('Post updated')),
                                      );
                                    }
                                  } else if (mounted) {
                                    setSheetState(() => saving = false);
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          body['message']?.toString() ?? 'Update failed',
                                        ),
                                        backgroundColor: Colors.red,
                                      ),
                                    );
                                  }
                                } catch (_) {
                                  setSheetState(() => saving = false);
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Connection error'),
                                        backgroundColor: Colors.red,
                                      ),
                                    );
                                  }
                                }
                              },
                        child: saving
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text(
                                'Save',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    titleController.dispose();
    contentController.dispose();
  }

  void _snack(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: error ? Colors.red : null),
    );
  }

  // Admin: remove any user's post. The owner gets an in-app notification + email (backend).
  Future<void> _adminDelete() async {
    if (_busy) return;
    final reason = await showModerationReasonDialog(
      context,
      title: 'Delete this post?',
      message: '${widget.post.authorName} will be notified. You can add a reason.',
      actionLabel: 'Delete',
    );
    if (reason == null) return;
    setState(() => _busy = true);
    try {
      final response = await ApiService.delete(
        '/community/admin/posts/${widget.post.id}',
        body: {'reason': reason},
      );
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200 && body['success'] == true) {
        _snack('Post deleted. The author was notified.');
        widget.onDeleted?.call();
      } else {
        _snack(body['message']?.toString() ?? 'Failed to delete post', error: true);
      }
    } catch (_) {
      _snack('Connection error', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // Admin: hide a post from the feed until it is restored from the flagged queue.
  Future<void> _adminFlag() async {
    if (_busy) return;
    final reason = await showModerationReasonDialog(
      context,
      title: 'Flag this post?',
      message: 'The post is hidden from the feed and ${widget.post.authorName} is notified.',
      actionLabel: 'Flag',
    );
    if (reason == null) return;
    setState(() => _busy = true);
    try {
      final response = await ApiService.post(
        '/community/admin/posts/${widget.post.id}/flag',
        {'reason': reason},
      );
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200 && body['success'] == true) {
        _snack('Post flagged. Restore it from the flagged queue if needed.');
        widget.onDeleted?.call();
      } else {
        _snack(body['message']?.toString() ?? 'Failed to flag post', error: true);
      }
    } catch (_) {
      _snack('Connection error', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _togglePin() async {
    if (_busy) return;
    final pin = !widget.post.isPinned;
    setState(() => _busy = true);
    try {
      final response = await ApiService.post(
        '/community/admin/posts/${widget.post.id}/${pin ? 'pin' : 'unpin'}',
        {},
      );
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200 && body['success'] == true) {
        widget.onUpdated?.call(widget.post.copyWith(isPinned: pin));
        _snack(pin ? 'Post pinned' : 'Post unpinned');
        widget.onRefreshRequested?.call();
      } else {
        _snack(body['message']?.toString() ?? 'Could not update pin', error: true);
      }
    } catch (_) {
      _snack('Connection error', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // Hide: the post disappears from this user's feed only. Undo brings it back.
  Future<void> _hidePost() async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    final refresh = widget.onRefreshRequested;
    final postId = widget.post.id;
    setState(() => _busy = true);
    try {
      final response = await ApiService.post('/community/hide-post/$postId', {});
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200 && body['success'] == true) {
        messenger.showSnackBar(
          SnackBar(
            content: const Text('Post hidden'),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () async {
                try {
                  await ApiService.delete('/community/hide-post/$postId');
                } catch (_) {}
                refresh?.call();
              },
            ),
          ),
        );
        widget.onDeleted?.call();
        return;
      }
      _snack(body['message']?.toString() ?? 'Could not hide post', error: true);
    } catch (_) {
      _snack('Connection error', error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _reportPost() async {
    if (_busy) return;
    final reason = await showModerationReasonDialog(
      context,
      title: 'Report this post?',
      message: 'Tell us what is wrong. Admins will review it.',
      actionLabel: 'Report',
      hint: 'What is the problem? (optional)',
    );
    if (reason == null) return;
    setState(() => _busy = true);
    var removed = false;
    try {
      final response = await ApiService.post(
        '/community/report-post/${widget.post.id}',
        {'reason': reason},
      );
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 201 && body['success'] == true) {
        _snack(body['message']?.toString() ?? 'Thanks for reporting');
        final data = body['data'];
        removed = data is Map && data['flagged'] == true;
      } else {
        _snack(body['message']?.toString() ?? 'Could not report post', error: true);
      }
    } catch (_) {
      _snack('Connection error', error: true);
    }
    if (removed) {
      widget.onDeleted?.call();
      return;
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _blockAuthor() async {
    if (_busy) return;
    final name = widget.post.authorName;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.dialogBg(context),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Block $name?',
          style: TextStyle(color: AppTheme.primaryText(context), fontWeight: FontWeight.w700),
        ),
        content: Text(
          'You will no longer see $name\'s posts and comments, and they will not see yours. '
          'You can unblock them anytime from the blocked users list.',
          style: TextStyle(color: AppTheme.secondaryText(context)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel', style: TextStyle(color: AppTheme.secondaryText(context))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Block'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      final response = await ApiService.post('/community/block/${widget.post.userId}', {});
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200 && body['success'] == true) {
        _snack('$name is blocked');
        widget.onDeleted?.call();
        widget.onRefreshRequested?.call();
        return;
      }
      _snack(body['message']?.toString() ?? 'Could not block user', error: true);
    } catch (_) {
      _snack('Connection error', error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  // Owner: stop (or resume) like / comment notifications for this post.
  Future<void> _toggleMute() async {
    if (_busy) return;
    final mute = !widget.post.isMuted;
    setState(() => _busy = true);
    try {
      final response = mute
          ? await ApiService.post('/community/mute-post/${widget.post.id}', {})
          : await ApiService.delete('/community/mute-post/${widget.post.id}');
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200 && body['success'] == true) {
        widget.onUpdated?.call(widget.post.copyWith(isMuted: mute));
        _snack(mute ? 'Notifications muted for this post' : 'Notifications turned on for this post');
      } else {
        _snack(body['message']?.toString() ?? 'Could not update notifications', error: true);
      }
    } catch (_) {
      _snack('Connection error', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _onMenuSelected(String value) {
    switch (value) {
      case 'share':
        _onShare();
        break;
      case 'edit':
        _showEditDialog();
        break;
      case 'delete':
        _confirmDelete();
        break;
      case 'hide':
        _hidePost();
        break;
      case 'report':
        _reportPost();
        break;
      case 'block':
        _blockAuthor();
        break;
      case 'mute':
        _toggleMute();
        break;
      case 'pin':
      case 'unpin':
        _togglePin();
        break;
      case 'flag':
        _adminFlag();
        break;
      case 'admin_delete':
        _adminDelete();
        break;
    }
  }

  Widget _commentPreviewRow() {
    final count = commentCount;
    if (count <= 0) {
      return Text(
        'No comments yet',
        style: TextStyle(
          color: AppTheme.secondaryText(context),
          fontSize: 12,
        ),
      );
    }

    final stackCount = count > 4 ? 4 : count;
    return GestureDetector(
      onTap: _showComments,
      child: Row(
        children: [
          SizedBox(
            width: stackCount * 14.0 + 10,
            height: 24,
            child: Stack(
              children: List.generate(stackCount, (index) {
                final color = _avatarPalette[(index + widget.post.id.hashCode.abs()) % _avatarPalette.length];
                return Positioned(
                  left: index * 14.0,
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: AppTheme.cardBg(context), width: 1.5),
                    ),
                    child: CircleAvatar(
                      radius: 10,
                      backgroundColor: color,
                    ),
                  ),
                );
              }),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$count ${count == 1 ? 'comment' : 'comments'}',
            style: TextStyle(color: AppTheme.secondaryText(context), fontSize: 12),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = widget.post.content;
    final isLong = content.length > 140;
    final snippet = (!_expanded && isLong) ? '${content.substring(0, 140).trimRight()}… ' : '$content ';

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(20),
        boxShadow: AppTheme.cardShadow(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: _avatarColorFor(widget.post.authorName),
                backgroundImage:
                    widget.post.authorAvatar != null ? NetworkImage(widget.post.authorAvatar!) : null,
                child: widget.post.authorAvatar == null
                    ? Text(
                        _getInitials(widget.post.authorName),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          widget.post.authorName,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: AppTheme.primaryText(context),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppTheme.tagBg(context),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            widget.post.tag,
                            style: TextStyle(
                              color: AppTheme.tagText(context),
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (widget.post.isPinned)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.push_pin, size: 13, color: Color(0xFFEA580C)),
                              const SizedBox(width: 3),
                              Text(
                                'Pinned',
                                style: TextStyle(
                                  color: const Color(0xFFEA580C),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.post.isEdited ? '${widget.post.timeAgo} · Edited' : widget.post.timeAgo,
                      style: TextStyle(color: AppTheme.secondaryText(context), fontSize: 11),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                icon: Icon(Icons.more_vert, color: AppTheme.secondaryText(context), size: 20),
                color: AppTheme.cardBg(context),
                onSelected: _onMenuSelected,
                itemBuilder: (context) => [
                  const PopupMenuItem(value: 'share', child: Text('Share')),
                  if (!_isOwner) const PopupMenuItem(value: 'hide', child: Text('Hide post')),
                  if (!_isOwner && !_isAdmin) ...[
                    const PopupMenuItem(value: 'report', child: Text('Report post')),
                    PopupMenuItem(
                      value: 'block',
                      child: Text(
                        'Block ${widget.post.authorName}',
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                  ],
                  if (_isOwner) ...[
                    PopupMenuItem(
                      value: 'mute',
                      child: Text(widget.post.isMuted ? 'Unmute notifications' : 'Mute notifications'),
                    ),
                    const PopupMenuItem(value: 'edit', child: Text('Edit')),
                    const PopupMenuItem(
                      value: 'delete',
                      child: Text('Delete', style: TextStyle(color: Colors.red)),
                    ),
                  ],
                  if (_isAdmin) ...[
                    PopupMenuItem(
                      value: widget.post.isPinned ? 'unpin' : 'pin',
                      child: Text(widget.post.isPinned ? 'Unpin post' : 'Pin post'),
                    ),
                    if (!_isOwner) ...[
                      const PopupMenuItem(value: 'flag', child: Text('Flag post')),
                      const PopupMenuItem(
                        value: 'admin_delete',
                        child: Text('Delete (admin)', style: TextStyle(color: Colors.red)),
                      ),
                    ],
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            widget.post.title,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              height: 1.3,
              color: AppTheme.primaryText(context),
            ),
          ),
          if (widget.post.imageUrl != null && widget.post.imageUrl!.isNotEmpty) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                widget.post.imageUrl!,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          ],
          const SizedBox(height: 8),
          GestureDetector(
            onTap: isLong ? () => setState(() => _expanded = !_expanded) : null,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: snippet,
                    style: TextStyle(
                      color: AppTheme.secondaryText(context),
                      fontSize: 13,
                      height: 1.5,
                      fontFamily: 'Inter',
                    ),
                  ),
                  if (isLong && !_expanded)
                    const TextSpan(
                      text: 'Read more',
                      style: TextStyle(
                        color: Color(0xFF007BFF),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        fontFamily: 'Inter',
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          _commentPreviewRow(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Divider(color: AppTheme.dividerColor(context), height: 1),
          ),
          Row(
            children: [
              // Heart toggles the like; the count opens the list of people who liked.
              GestureDetector(
                onTap: _toggleLike,
                behavior: HitTestBehavior.opaque,
                child: Icon(
                  isLiked ? Icons.favorite : Icons.favorite_border,
                  size: 18,
                  color: isLiked ? Colors.red : AppTheme.secondaryText(context),
                ),
              ),
              GestureDetector(
                onTap: likeCount > 0
                    ? () => showLikesSheet(
                          context,
                          endpoint: '/community/post/${widget.post.id}/likes',
                        )
                    : null,
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.only(left: 6, right: 4, top: 4, bottom: 4),
                  child: Text(
                    '$likeCount',
                    style: TextStyle(
                      color: isLiked ? Colors.red : AppTheme.secondaryText(context),
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 18),
              _action(
                Icons.chat_bubble_outline,
                '$commentCount',
                AppTheme.secondaryText(context),
                _showComments,
              ),
              const SizedBox(width: 18),
              _action(
                Icons.share_outlined,
                'Share',
                AppTheme.secondaryText(context),
                _onShare,
              ),
              // Bookmark — no backend API yet (hidden until wired)
              // const Spacer(),
              // GestureDetector(
              //   onTap: () => setState(() => isBookmarked = !isBookmarked),
              //   child: Icon(
              //     isBookmarked ? Icons.bookmark : Icons.bookmark_border,
              //     color: isBookmarked ? const Color(0xFF007BFF) : AppTheme.secondaryText(context),
              //     size: 20,
              //   ),
              // ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _action(IconData icon, String label, Color color, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: color == Colors.red ? color : AppTheme.secondaryText(context),
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}
