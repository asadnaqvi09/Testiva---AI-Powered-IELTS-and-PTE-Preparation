import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:frontend/widgets/app_theme.dart';
import 'package:frontend/core/utils/responsive.dart';
import '../../core/database/local_db.dart';
import '../../core/services/api_service.dart';
import '../../core/services/connectivity_service.dart';
import '../../core/services/offline_pack_service.dart';
import '../../core/services/user_notifier.dart';
import '../../data/demo/demo_mock_catalog.dart';
import '../../data/models/mock_test_model.dart';
import '../../widgets/app_header.dart';
import '../../widgets/app_status_view.dart';
import '../../widgets/custom_drawer.dart';
import 'test_overview_screen.dart';
import 'widgets/download_offline_pack_button.dart';
import 'widgets/mock_test_card.dart';
import '../dashboard/home/widgets/premium_modal.dart';

class MocksScreen extends StatefulWidget {
  final VoidCallback onStartTestRequested;

  const MocksScreen({
    super.key,
    required this.onStartTestRequested,
  });

  @override
  State<MocksScreen> createState() => _MocksScreenState();
}

class _MocksScreenState extends State<MocksScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  List<MockTest> _mocks = [];
  bool _isLoading = false;
  String _errorMessage = '';
  String _filter = 'All';
  Set<String> _offlineReadyIds = {};
  bool _isOnline = true;
  bool _packDownloading = false;
  double _packProgress = 0;
  String _packProgressLabel = '';

  @override
  void initState() {
    super.initState();
    UserNotifier.notifier.addListener(_onUserChanged);
    ConnectivityService.instance.addListener(_onConnectivityChanged);
    _isOnline = ConnectivityService.instance.isOnline;
    _fetchMocks();
  }

  void _onUserChanged() {
    if (mounted) _fetchMocks();
  }

  void _onConnectivityChanged(bool online) {
    if (!mounted) return;
    setState(() => _isOnline = online);
  }

  @override
  void dispose() {
    UserNotifier.notifier.removeListener(_onUserChanged);
    ConnectivityService.instance.removeListener(_onConnectivityChanged);
    super.dispose();
  }

  Future<void> _refreshOfflineReadyIds() async {
    final ids = await LocalDb.instance.getCachedTestIds();
    if (!mounted) return;
    setState(() => _offlineReadyIds = ids);
  }

  List<MockTest> get _downloadableMocks =>
      _mocks.where((m) => !_isMockLocked(m) && m.id.isNotEmpty).toList();

  bool _hasFullTestAccess() {
    final user = UserNotifier.notifier.value;
    final role = user['role']?.toString().toLowerCase();
    final sub = user['subscription']?.toString().toLowerCase();
    final unlocked = user['unlocked_exam']?.toString().toUpperCase();
    return role == 'admin' || sub == 'premium' || unlocked == 'BOTH';
  }

  bool _isPaidPlan() {
    final sub =
        UserNotifier.notifier.value['subscription']?.toString().toLowerCase();
    final role =
        UserNotifier.notifier.value['role']?.toString().toLowerCase();
    return role == 'admin' || sub == 'basic' || sub == 'premium';
  }

  // clean and optimized code — exam track OR premium-flagged mock
  bool _isMockLocked(MockTest mock) {
    if (!_canAccessExam(mock.examType)) return true;
    if (mock.isPremium && !_isPaidPlan()) return true;
    return false;
  }

  bool _canAccessExam(String examType) {
    final upper = examType.toUpperCase();
    if (_hasFullTestAccess()) return true;
    final user = UserNotifier.notifier.value;
    final unlocked = user['unlocked_exam']?.toString().toUpperCase();
    if (unlocked == 'IELTS' || unlocked == 'PTE') return unlocked == upper;
    final preference =
        (user['preference']?.toString() ?? 'IELTS').toUpperCase();
    return preference == upper;
  }

  String? get _examQuery {
    if (_filter == 'IELTS') return _canAccessExam('IELTS') ? 'IELTS' : null;
    if (_filter == 'PTE') return _canAccessExam('PTE') ? 'PTE' : null;
    if (_hasFullTestAccess()) return 'ALL';
    final unlocked =
        UserNotifier.notifier.value['unlocked_exam']?.toString().toUpperCase();
    if (unlocked == 'IELTS' || unlocked == 'PTE') return unlocked;
    return UserNotifier.notifier.value['preference']?.toString() ?? 'IELTS';
  }

  Future<void> _fetchMocks() async {
    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });
    try {
      await LocalDb.instance.purgeDisallowedCaches(
        canIelts: _canAccessExam('IELTS'),
        canPte: _canAccessExam('PTE'),
      );

      final examType = _examQuery;
      if (examType == null) {
        setState(() {
          _mocks = [];
          _errorMessage = 'plan_locked';
          _isLoading = false;
        });
        return;
      }

      final online = await ConnectivityService.instance.checkOnline();

      if (online) {
        try {
          final endpoint = examType == 'ALL'
              ? '/content/test/mobile/dashboard'
              : '/content/test/mobile/dashboard?exam_type=$examType';
          final response = await ApiService.get(endpoint);

          if (kDebugMode) {
            debugPrint('Mocks dashboard: ${response.statusCode}');
          }

          if (response.statusCode == 200) {
            final body = jsonDecode(response.body);
            if (body['success'] == true) {
              final List list = body['data'] as List;
              // This is a comment: IELTS + PTE only (TOEFL not supported)
              final allowed = list.where((item) {
                final map = item as Map<String, dynamic>;
                final type =
                    (map['exam_type'] ?? map['examType'] ?? '').toString().toUpperCase();
                if (type != 'IELTS' && type != 'PTE') return false;
                return _canAccessExam(type);
              }).toList();
              await LocalDb.instance.cacheMockDashboard(
                examType: examType,
                items: allowed,
              );
              if (allowed.isEmpty) {
                // clean and optimized code — keep demos usable when DB has no published mocks
                _applyDemoMocks(examType);
                return;
              }
              _applyMockList(allowed);
              return;
            }
            _errorMessage = 'Could not load mock tests.';
            return;
          }
          _errorMessage = 'Server error (${response.statusCode})';
        } catch (e) {
          final loaded = await _loadCachedMocks(examType);
          if (loaded) return;
          // clean and optimized code — offline-first seed (no prior online required)
          _applyDemoMocks(examType);
        }
      } else {
        final loaded = await _loadCachedMocks(examType);
        if (!loaded) {
          _applyDemoMocks(examType);
        }
      }
    } catch (e) {
      final examType = _examQuery;
      if (examType != null) {
        final loaded = await _loadCachedMocks(examType);
        if (loaded) return;
        _applyDemoMocks(examType);
      } else {
        _errorMessage = 'Connection error: $e';
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _applyDemoMocks(String examType) {
    final demo = DemoMockCatalog.offlineReady(examType);
    if (demo.isEmpty) {
      setState(() {
        _mocks = [];
        _errorMessage =
            'No offline mocks for this track. Connect once to sync, or unlock via Premium.';
      });
      return;
    }
    _errorMessage = '';
    _applyMockList(demo);
  }

  void _applyMockList(List list) {
    var items = list
        .map<MockTest>((item) => MockTest.fromJson(item as Map<String, dynamic>))
        .where((m) => m.examType == 'IELTS' || m.examType == 'PTE')
        .toList();
    if (_filter == 'IELTS') {
      items = items.where((m) => m.examType == 'IELTS').toList();
    } else if (_filter == 'PTE') {
      items = items.where((m) => m.examType == 'PTE').toList();
    }
    setState(() => _mocks = items);
    if (_mocks.isEmpty) {
      _errorMessage = 'No published mock tests yet. Create one in the Admin panel.';
    }
    unawaited(_refreshOfflineReadyIds());
  }

  Future<void> _downloadOfflinePack() async {
    final examType = _examQuery;
    if (examType == null) return;

    final targets = _downloadableMocks;
    if (targets.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No unlocked mocks available to download.')),
      );
      return;
    }

    if (!_isOnline) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Connect to the internet to download the offline pack.'),
        ),
      );
      return;
    }

    setState(() {
      _packDownloading = true;
      _packProgress = 0;
      _packProgressLabel = 'Starting download…';
    });

    final result = await OfflinePackService.instance.downloadPack(
      examType: examType,
      mocks: targets,
      onProgress: (p) {
        if (!mounted) return;
        setState(() {
          _packProgress = p.fraction;
          _packProgressLabel = p.message;
        });
      },
    );

    await _refreshOfflineReadyIds();

    if (!mounted) return;
    setState(() {
      _packDownloading = false;
      _packProgress = result.success ? 1 : _packProgress;
      _packProgressLabel = '';
    });

    final failed = result.failedTestIds.length;
    final msg = result.success
        ? failed == 0
            ? 'Offline pack ready: ${result.cachedTests} test(s), ${result.audioFiles} audio file(s).'
            : 'Partial pack: ${result.cachedTests} ready, $failed failed.'
        : (result.error ?? 'Offline pack download failed.');
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<bool> _loadCachedMocks(String examType) async {
    final cached = await LocalDb.instance.getCachedMockDashboard(examType);
    if (cached == null || cached.isEmpty) return false;
    _applyMockList(cached);
    return true;
  }

  void _openMock(MockTest mock) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => TestOverviewScreen(
          testId: mock.id,
          testTitle: mock.title,
          examType: mock.examType,
          testCategory: mock.testCategory,
          questionCount: mock.totalQuestions,
          duration: mock.totalDuration,
          difficulty: mock.difficultyLevel,
          minBand: mock.minRequiredBand,
          questionTypes: mock.subQuestionTypeIndicators,
        ),
      ),
    ).then((value) {
      _fetchMocks();
      if (value == 'switch_to_mocks') widget.onStartTestRequested();
    });
  }

  String get _sectionLabel {
    if (_filter != 'All') return _filter.toUpperCase();
    if (_hasFullTestAccess()) return 'ALL EXAMS';
    return (UserNotifier.notifier.value['preference']?.toString() ?? 'IELTS').toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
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
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxW),
          child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Mock Tests',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: Responsive.scale(context, 24),
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primaryText(context),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _isLoading
                      ? 'Loading tests…'
                      : '${_mocks.length} of ${_mocks.length} tests available',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 14,
                    color: AppTheme.secondaryText(context),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          if (!_hasFullTestAccess()) ...[
            const SizedBox(height: 14),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              child: GestureDetector(
                onTap: () {
                  showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => const PremiumModal(),
                  );
                },
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: const LinearGradient(
                      colors: [Color(0xFF7E22CE), Color(0xFF3B82F6)],
                    ),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.workspace_premium_outlined, color: Colors.white, size: 20),
                      SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Upgrade to Basic — unlock mock tests Rs399/mo',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Access all IELTS mock tests',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right, color: Colors.white),
                    ],
                  ),
                ),
              ),
            ),
          ],
          if (_mocks.isNotEmpty && _errorMessage != 'plan_locked') ...[
            const SizedBox(height: 12),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              child: DownloadOfflinePackButton(
                isDownloading: _packDownloading,
                isOnline: _isOnline,
                cachedCount: _downloadableMocks
                    .where((m) => _offlineReadyIds.contains(m.id))
                    .length,
                totalCount: _downloadableMocks.length,
                progress: _packProgress,
                progressLabel: _packProgressLabel,
                onPressed: _packDownloading ? null : _downloadOfflinePack,
              ),
            ),
          ],
          const SizedBox(height: 14),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: hPad - 4),
              children: ['All', 'IELTS', 'PTE'].map((f) {
                final active = _filter == f;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    onTap: () {
                      setState(() => _filter = f);
                      _fetchMocks();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: active ? const Color(0xFF007BFF) : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Text(
                        f,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          color: active ? Colors.white : AppTheme.primaryText(context),
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 8),
          if (_mocks.isNotEmpty)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              child: Text(
                _sectionLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                  color: AppTheme.secondaryText(context),
                ),
              ),
            ),
          Expanded(
            child: _isLoading
                ? const AppStatusView.loading(
                    title: 'Loading mocks…',
                    message: 'Fetching the latest practice tests for you',
                  )
                : _errorMessage.isNotEmpty
                    ? _errorView()
                    : RefreshIndicator(
                        onRefresh: _fetchMocks,
                        child: ListView.builder(
                          padding: EdgeInsets.fromLTRB(hPad - 4, 16, hPad - 4, 16),
                          itemCount: _mocks.length,
                          itemBuilder: (context, index) {
                            final locked = _isMockLocked(_mocks[index]);
                            return MockTestCard(
                              mock: _mocks[index],
                              isLocked: locked,
                              isOfflineReady:
                                  _offlineReadyIds.contains(_mocks[index].id),
                              onTap: () {
                                if (locked) {
                                  _showPlanLocked(context);
                                } else {
                                  _openMock(_mocks[index]);
                                }
                              },
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
        ),
      ),
    );
  }

  void _showPlanLocked(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.dialogBg(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AppStatusView.planLocked(
              onAction: () {
                Navigator.pop(sheetContext);
                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (_) => const PremiumModal(),
                );
              },
              secondaryLabel: 'Not now',
              onSecondary: () => Navigator.pop(sheetContext),
            ),
          ),
        );
      },
    );
  }

  Widget _errorView() {
    if (_errorMessage == 'plan_locked') {
      return AppStatusView.planLocked(
        onAction: () {
          showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            builder: (_) => const PremiumModal(),
          );
        },
        secondaryLabel: 'Refresh',
        onSecondary: _fetchMocks,
      );
    }

    return AppStatusView.error(
      title: 'Unable to load mocks',
      message: _errorMessage,
      actionLabel: 'Retry',
      onAction: _fetchMocks,
    );
  }
}
