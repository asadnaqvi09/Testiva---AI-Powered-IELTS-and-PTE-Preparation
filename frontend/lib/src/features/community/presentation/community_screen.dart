import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../providers/notification_provider.dart';
import '../../../../widgets/custom_drawer.dart';
import '../../../../widgets/app_header.dart';
import '../../../../widgets/app_theme.dart';
import 'package:frontend/core/utils/responsive.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/local_db.dart';
import '../../../../core/services/api_service.dart';
import '../../../../core/services/socket_service.dart';
import '../../../../core/services/user_notifier.dart';
import '../../../../data/models/community_post_model.dart';
import 'widgets/community_post_card.dart';
import 'widgets/community_filter_chips.dart';
import 'flagged_posts_screen.dart';
import 'widgets/blocked_users_sheet.dart';

class CommunityScreen extends StatefulWidget {
  const CommunityScreen({super.key});

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _postKeys = {};
  List<CommunityPostModel> _posts = [];
  bool _isLoading = false;
  bool _loadingMore = false;
  bool _hasMore = true;
  int _page = 1;
  String _selectedFilter = 'All';
  int _onlineCount = 0;
  String? _highlightPostId;
  NotificationProvider? _notifProvider;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadData();
    _initSocket();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _notifProvider?.removeListener(_consumePendingPost);
    _notifProvider = context.read<NotificationProvider>();
    _notifProvider!.addListener(_consumePendingPost);
    WidgetsBinding.instance.addPostFrameCallback((_) => _consumePendingPost());
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _notifProvider?.removeListener(_consumePendingPost);
    _detachSocketListeners();
    socketService.removeConnectListener(_attachSocketListeners);
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _loadingMore || !_hasMore) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 240) {
      _fetchPosts(loadMore: true);
    }
  }

  Future<void> _consumePendingPost() async {
    final postId = _notifProvider?.pendingPostId?.trim();
    if (postId == null || postId.isEmpty) return;
    _notifProvider?.clearPendingPostId();
    // Wait a frame so Dashboard can switch to the Community tab first.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (!mounted) return;
    await _openDeepLinkedPost(postId);
  }

  Future<void> _openDeepLinkedPost(String postId) async {
    if (!mounted) return;
    setState(() => _highlightPostId = postId);

    var index = _posts.indexWhere((p) => p.id == postId);
    if (index == -1) {
      try {
        final response = await ApiService.get('/community/get-post/$postId');
        if (response.statusCode == 200) {
          final body = jsonDecode(response.body);
          if (body['success'] == true && body['data'] is Map) {
            final post = CommunityPostModel.fromJson(
              Map<String, dynamic>.from(body['data'] as Map),
            );
            if (!_isToeflContent(post.tag, post.title, post.content) &&
                mounted) {
              setState(() {
                _posts.removeWhere((p) => p.id == post.id);
                _posts = [post, ..._posts];
              });
              index = 0;
            }
          }
        }
      } catch (e) {
        debugPrint('[Community] deep-link fetch failed: $e');
      }
    }

    if (!mounted || index < 0) {
      if (mounted && index < 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Post not found or no longer available'),
          ),
        );
      }
      return;
    }

    // Retry ensureVisible — list may still be laying out after tab switch.
    for (var attempt = 0; attempt < 5; attempt++) {
      await Future<void>.delayed(Duration(milliseconds: attempt == 0 ? 120 : 80));
      if (!mounted) return;
      final key = _postKeys.putIfAbsent(postId, GlobalKey.new);
      final ctx = key.currentContext;
      if (ctx != null && ctx.mounted) {
        await Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 350),
          alignment: 0.1,
          curve: Curves.easeOutCubic,
        );
        break;
      }
    }

    // Clear highlight after a short beat.
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    if (mounted && _highlightPostId == postId) {
      setState(() => _highlightPostId = null);
    }
  }

  Future<void> _initSocket() async {
    await socketService.connect();
    _attachSocketListeners();
    socketService.onConnect(_attachSocketListeners);
  }

  void _attachSocketListeners() {
    socketService.off('post_created', _handlePostCreated);
    socketService.off('post_like_updated', _handlePostLikeUpdated);
    socketService.off('comment_created', _handleCommentCreated);
    socketService.off('post:removed', _handlePostRemoved);
    socketService.off('online_count', _handleOnlineCount);
    socketService.on('post_created', _handlePostCreated);
    socketService.on('post_like_updated', _handlePostLikeUpdated);
    socketService.on('comment_created', _handleCommentCreated);
    socketService.on('post:removed', _handlePostRemoved);
    socketService.on('online_count', _handleOnlineCount);
  }

  void _detachSocketListeners() {
    socketService.off('post_created', _handlePostCreated);
    socketService.off('post_like_updated', _handlePostLikeUpdated);
    socketService.off('comment_created', _handleCommentCreated);
    socketService.off('post:removed', _handlePostRemoved);
    socketService.off('online_count', _handleOnlineCount);
  }

  bool _isToeflContent(String tag, [String title = '', String content = '']) {
    final blob = '$tag $title $content'.toLowerCase();
    return blob.contains('toefl');
  }

  bool _matchesFilter(String topicTag) {
    if (_isToeflContent(topicTag)) return false;
    if (_selectedFilter == 'All' ||
        _selectedFilter == 'Popular' ||
        _selectedFilter == 'Recent') {
      return true;
    }
    return _selectedFilter == topicTag;
  }

  void _handlePostCreated(dynamic data) {
    if (data is! Map) return;
    try {
      final map = Map<String, dynamic>.from(data);
      // Shadow-flagged posts must not appear in the public feed
      if (map['is_flagged'] == true) return;
      final post = CommunityPostModel.fromJson(map);
      if (_isToeflContent(post.tag, post.title, post.content)) return;
      if (!_matchesFilter(post.tag)) return;
      if (_posts.any((p) => p.id == post.id)) return;
      if (!mounted) return;
      setState(() {
        _posts = [post, ..._posts];
      });
    } catch (e) {
      debugPrint('[Community] post_created parse error: $e');
    }
  }

  void _handlePostLikeUpdated(dynamic data) {
    if (data is! Map) return;
    final postId = data['postId']?.toString();
    final likeCount = (data['likeCount'] as num?)?.toInt();
    if (postId == null || likeCount == null) return;
    final index = _posts.indexWhere((p) => p.id == postId);
    if (index == -1) return;
    if (!mounted) return;
    setState(() {
      _posts[index] = _posts[index].copyWith(likes: likeCount);
    });
  }

  void _handleCommentCreated(dynamic data) {
    if (data is! Map) return;
    final comment = data['comment'];
    final postId = data['postId']?.toString() ??
        (comment is Map ? comment['post_id']?.toString() : null);
    if (postId == null) return;
    final index = _posts.indexWhere((p) => p.id == postId);
    if (index == -1) return;
    if (!mounted) return;
    final authoritative = (data['commentCount'] as num?)?.toInt();
    setState(() {
      _posts[index] = _posts[index].copyWith(
        comments: authoritative ?? (_posts[index].comments + 1),
      );
    });
  }

  void _handlePostRemoved(dynamic data) {
    if (data is! Map) return;
    final postId = data['postId']?.toString();
    if (postId == null) return;
    if (!mounted) return;
    setState(() {
      _posts.removeWhere((p) => p.id == postId);
    });
  }

  void _handleOnlineCount(dynamic data) {
    if (data is! Map) return;
    final count = data['count'];
    if (count is! int) return;
    if (!mounted) return;
    setState(() {
      _onlineCount = count;
    });
  }

  bool get _isAdmin => UserNotifier.notifier.value['role']?.toString() == 'admin';

  int? _pinnedFirst(CommunityPostModel a, CommunityPostModel b) {
    if (a.isPinned == b.isPinned) return null;
    return a.isPinned ? -1 : 1;
  }

  Future<void> _openFlaggedQueue() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const FlaggedPostsScreen()),
    );
    if (mounted) _fetchPosts();
  }

  Future<void> _openBlockedUsers() async {
    await showBlockedUsersSheet(context);
    if (mounted) _fetchPosts();
  }

  Future<void> _loadData() async {
    await Future.wait([
      _fetchPosts(),
      _fetchOnlineUsers(),
    ]);
  }

  Future<void> _fetchOnlineUsers() async {
    try {
      final response = await ApiService.get('/community/meta/online-users');
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body);
        if (body['success'] == true) {
          setState(() {
            _onlineCount = body['data']['online_count'] as int? ?? 0;
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _fetchPosts({bool loadMore = false}) async {
    if (loadMore) {
      if (_loadingMore || !_hasMore) return;
      setState(() => _loadingMore = true);
    } else {
      setState(() {
        _isLoading = true;
        _page = 1;
        _hasMore = true;
      });
    }

    final nextPage = loadMore ? _page + 1 : 1;
    try {
      final params = <String>['page=$nextPage'];
      if (_selectedFilter != 'All' &&
          _selectedFilter != 'Popular' &&
          _selectedFilter != 'Recent') {
        params.add('topic_tag=$_selectedFilter');
      }
      final endpoint = '/community/get-posts?${params.join('&')}';
      final response = await ApiService.get(endpoint);
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body);
        if (body['success'] == true) {
          final List list = body['data'] as List? ?? [];
          final parsed = list
              .map((item) =>
                  CommunityPostModel.fromJson(item as Map<String, dynamic>))
              .where((p) => !_isToeflContent(p.tag, p.title, p.content))
              .toList();

          final meta = body['meta'];
          final totalPages = meta is Map
              ? ((meta['totalPages'] ?? meta['pages'] ?? meta['total_pages']) as num?)?.toInt() ?? nextPage
              : nextPage;
          final hasMore = meta is Map
              ? nextPage < totalPages
              : parsed.length >= 10;

          setState(() {
            if (loadMore) {
              final existing = _posts.map((p) => p.id).toSet();
              _posts = [
                ..._posts,
                ...parsed.where((p) => !existing.contains(p.id)),
              ];
            } else {
              _posts = parsed;
            }
            // Pinned (announcement) posts always stay on top.
            if (_selectedFilter == 'Popular') {
              _posts.sort((a, b) => _pinnedFirst(a, b) ?? b.likes.compareTo(a.likes));
            } else if (_selectedFilter == 'Recent') {
              _posts.sort((a, b) => _pinnedFirst(a, b) ?? b.createdAt.compareTo(a.createdAt));
            }
            _page = nextPage;
            _hasMore = hasMore;
          });
        }
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _loadingMore = false;
    });
  }

  void _showCreatePostSheet() {
    final titleController = TextEditingController();
    final contentController = TextEditingController();
    String selectedTag = 'General';
    String? pickedImagePath;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: AppTheme.cardBg(context),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                ),
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Create Post',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.primaryText(context),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(context),
                          icon: Icon(Icons.close, color: AppTheme.iconColor(context)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: titleController,
                      style: TextStyle(color: AppTheme.primaryText(context)),
                      decoration: InputDecoration(
                        labelText: 'Title',
                        hintText: 'What is your question or tip?',
                        labelStyle: TextStyle(color: AppTheme.secondaryText(context)),
                        hintStyle: TextStyle(color: AppTheme.secondaryText(context)),
                        filled: true,
                        fillColor: AppTheme.inputFill(context),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: AppTheme.borderColor(context)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: contentController,
                      maxLines: 4,
                      style: TextStyle(color: AppTheme.primaryText(context)),
                      decoration: InputDecoration(
                        labelText: 'Content',
                        hintText: 'Provide details about your question or tip...',
                        labelStyle: TextStyle(color: AppTheme.secondaryText(context)),
                        hintStyle: TextStyle(color: AppTheme.secondaryText(context)),
                        filled: true,
                        fillColor: AppTheme.inputFill(context),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: AppTheme.borderColor(context)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    // L5 — optional image attach
                    Row(
                      children: [
                        TextButton.icon(
                          onPressed: () async {
                            final picker = ImagePicker();
                            final file = await picker.pickImage(
                              source: ImageSource.gallery,
                              maxWidth: 1600,
                              imageQuality: 85,
                            );
                            if (file != null) {
                              setSheetState(() => pickedImagePath = file.path);
                            }
                          },
                          icon: const Icon(Icons.image_outlined, size: 20),
                          label: Text(
                            pickedImagePath == null ? 'Add image' : 'Change image',
                          ),
                        ),
                        if (pickedImagePath != null) ...[
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Remove image',
                            onPressed: () =>
                                setSheetState(() => pickedImagePath = null),
                            icon: const Icon(Icons.close, size: 18),
                          ),
                        ],
                      ],
                    ),
                    if (pickedImagePath != null) ...[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.file(
                          File(pickedImagePath!),
                          height: 120,
                          width: double.infinity,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Text(
                          'Topic Tag: ',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppTheme.primaryText(context),
                          ),
                        ),
                        const SizedBox(width: 8),
                        DropdownButton<String>(
                          value: selectedTag,
                          items: ['General', 'IELTS', 'PTE'].map((tag) {
                            return DropdownMenuItem<String>(
                              value: tag,
                              child: Text(tag),
                            );
                          }).toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setSheetState(() {
                                selectedTag = val;
                              });
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () async {
                          if (titleController.text.trim().isEmpty ||
                              contentController.text.trim().isEmpty) {
                            return;
                          }
                          Navigator.pop(context);
                          await _createPost(
                            titleController.text.trim(),
                            contentController.text.trim(),
                            selectedTag,
                            imagePath: pickedImagePath,
                          );
                        },
                        child: const Text(
                          'Post',
                          style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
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
  }

  Future<void> _createPost(
    String title,
    String content,
    String tag, {
    String? imagePath,
  }) async {
    setState(() => _isLoading = true);
    try {
      String? imageUrl;
      if (imagePath != null && imagePath.isNotEmpty) {
        final up = await ApiService.uploadCommunityImage(imagePath);
        if (up.statusCode == 200) {
          final upBody = jsonDecode(up.body);
          imageUrl = upBody['data']?['image_url']?.toString();
        } else {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Image upload failed — posting without image'),
                backgroundColor: Colors.orange,
              ),
            );
          }
        }
      }
      // This is a comment: offline draft queue when network fails
      final payload = <String, dynamic>{
        'title': title,
        'content': content,
        'topic_tag': tag,
      };
      if (imageUrl != null && imageUrl.isNotEmpty) {
        payload['image_url'] = imageUrl;
      }
      final response = await ApiService.post('/community/create-post', payload);
      if (response.statusCode == 201) {
        final body = jsonDecode(response.body);
        if (body['success'] == true) {
          final data = body['data'];
          final moderation = body['moderation'];
          final isFlagged = (data is Map && data['is_flagged'] == true) ||
              (moderation is Map && moderation['is_flagged'] == true);

          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  isFlagged
                      ? (moderation is Map
                          ? (moderation['message']?.toString() ??
                              'Your post is under review and hidden from the feed until approved.')
                          : 'Your post is under review and hidden from the feed until approved.')
                      : 'Post created successfully!',
                ),
                backgroundColor: isFlagged ? Colors.orange.shade800 : null,
              ),
            );
          }

          if (!isFlagged && data is Map) {
            _handlePostCreated(data);
          } else if (!isFlagged) {
            _fetchPosts();
          }
        }
      } else {
        final body = jsonDecode(response.body);
        String errMsg = body['message'] ?? 'Failed to create post';
        if (body['errors'] != null && body['errors'] is List) {
          errMsg = (body['errors'] as List).join(', ');
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(errMsg), backgroundColor: Colors.red),
          );
        }
      }
    } catch (e) {
      debugPrint('Error creating post: $e');
      // This is a comment: queue draft for later sync when offline
      try {
        final localId = const Uuid().v4();
        await LocalDb.instance.saveCommunityDraft(
          localId: localId,
          payload: {
            'title': title,
            'content': content,
            'topic_tag': tag,
          },
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Offline: post saved as draft and will sync later.'),
              backgroundColor: Colors.orange,
            ),
          );
        }
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Connection error: Failed to reach server'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final unread = context.watch<NotificationProvider>().unreadCount;
    final hPad = Responsive.horizontalPadding(context);
    final maxW = Responsive.isWide(context)
        ? Responsive.contentMaxWide
        : Responsive.isTablet(context)
            ? Responsive.contentMaxTablet
            : double.infinity;

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: AppTheme.scaffoldBg(context),
      drawer: const CustomDrawer(),
      appBar: AppHeader(scaffoldKey: _scaffoldKey, showBackButton: false),
      // bottom: false — dashboard bottom nav owns the system inset.
      body: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxW),
            child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          'Community',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: Responsive.scale(context, 24),
                            fontWeight: FontWeight.w700,
                            color: AppTheme.primaryText(context),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDCFCE7),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const CircleAvatar(radius: 4, backgroundColor: Color(0xFF16A34A)),
                            const SizedBox(width: 6),
                            Text(
                              '$_onlineCount online',
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                color: Color(0xFF15803D),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (_isAdmin) ...[
                        GestureDetector(
                          onTap: _openFlaggedQueue,
                          child: const Icon(
                            Icons.flag_outlined,
                            color: Color(0xFFEA580C),
                            size: 26,
                          ),
                        ),
                        const SizedBox(width: 12),
                      ],
                      if (!_isAdmin) ...[
                        GestureDetector(
                          onTap: _openBlockedUsers,
                          child: Icon(
                            Icons.person_off_outlined,
                            color: AppTheme.secondaryText(context),
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                      ],
                      GestureDetector(
                        onTap: () => Navigator.pushNamed(context, '/notifications'),
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            const Icon(
                              Icons.notifications_none_rounded,
                              color: Color(0xFF007BFF),
                              size: 26,
                            ),
                            if (unread > 0)
                              Positioned(
                                right: -4,
                                top: -4,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFEF4444),
                                    borderRadius: BorderRadius.all(Radius.circular(10)),
                                  ),
                                  child: Text(
                                    unread > 99 ? '99+' : '$unread',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 9,
                                      fontWeight: FontWeight.w700,
                                      height: 1.3,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Share tips, ask questions, find study partners',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      color: AppTheme.secondaryText(context),
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: CommunityFilterChips(
                selectedFilter: _selectedFilter,
                onFilterSelected: (filter) {
                  setState(() {
                    _selectedFilter = filter;
                  });
                  _fetchPosts();
                },
              ),
            ),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _posts.isEmpty
                      ? Center(
                          child: Text(
                            'No posts found',
                            style: TextStyle(color: AppTheme.secondaryText(context)),
                          ),
                        )
                      : ListView.builder(
                          controller: _scrollController,
                          padding: EdgeInsets.symmetric(horizontal: hPad),
                          itemCount: _posts.length + (_hasMore ? 1 : 0),
                          physics: const BouncingScrollPhysics(),
                          itemBuilder: (context, index) {
                            if (index >= _posts.length) {
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 20),
                                child: Center(
                                  child: _loadingMore
                                      ? const SizedBox(
                                          width: 22,
                                          height: 22,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              );
                            }
                            final post = _posts[index];
                            final postKey =
                                _postKeys.putIfAbsent(post.id, GlobalKey.new);
                            final highlighted = _highlightPostId == post.id;
                            return Container(
                              key: postKey,
                              margin: const EdgeInsets.only(bottom: 4),
                              decoration: highlighted
                                  ? BoxDecoration(
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(
                                        color: AppColors.primary
                                            .withValues(alpha: 0.55),
                                        width: 1.5,
                                      ),
                                    )
                                  : null,
                              child: CommunityPostCard(
                                key: ValueKey(post.id),
                                post: post,
                                onRefreshRequested: () => _fetchPosts(),
                                onDeleted: () {
                                  setState(() {
                                    _posts = _posts
                                        .where((p) => p.id != post.id)
                                        .toList();
                                  });
                                },
                                onUpdated: (updated) {
                                  setState(() {
                                    _posts = _posts
                                        .map((p) =>
                                            p.id == updated.id ? updated : p)
                                        .toList();
                                  });
                                },
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showCreatePostSheet,
        backgroundColor: AppColors.primary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(50)),
        child: const Icon(Icons.add, color: Colors.white, size: 30),
      ),
    );
  }
}
