import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/database_service.dart';
import '../../services/pc_connection_service.dart';
import '../../services/silent_executor.dart';
import '../../services/orbtr_service.dart';
import 'package:orbtr_link/orbtr_link.dart' show PairRequest;
import 'dart:async';
import '../theme/app_theme.dart';
import '../widgets/tag_picker_sheet.dart';
import 'conectr_logs_screen.dart';
import 'nfc_writer_screen.dart';
import 'settings_screen.dart';
import 'tag_manager_screen.dart';
import 'devices_screen.dart';
import 'tag_toolkit_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  int _tagCount = 0;
  int _pcCount = 0;
  int _logCount = 0;
  int _logsSentToday = 0;
  int _savedTagCount = 0;
  int _tapsToday = 0;
  int _tapsOkToday = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadCounts();
    _pairSub = OrbtrService().pairRequests.listen(_onPairRequest);
  }

  StreamSubscription<PairRequest>? _pairSub;

  /// Another device asks to pair: show its code so the person can check it
  /// matches, then accept or reject.
  Future<void> _onPairRequest(PairRequest r) async {
    if (!mounted) return;
    final code = '${r.code.substring(0, 3)} ${r.code.substring(3)}';
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceHigh,
        title: Text('Pair with ${r.peer.name}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Only accept if the other screen shows this same code.',
                style: TextStyle(color: AppColors.textSecondary)),
            const SizedBox(height: 16),
            Text(code, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: 2)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Reject')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Accept')),
        ],
      ),
    );
    if (ok == true) {
      await r.accept();
    } else {
      await r.reject();
    }
    _loadCounts();
  }

  @override
  void dispose() {
    _pairSub?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadCounts() async {
    try {
      final db = context.read<DatabaseService>();
      final tags = await db.getAllTags();
      final pcs = OrbtrService().paired;
      final legacyPcs = await db.getPairedPcs();
      final logs = await db.getAllConectrLogs();
      final today = await db.todayScanCounts();
      final sent = await db.todayConectrSends();
      final saved = await db.getSavedTags();
      if (!mounted) return;
      setState(() {
        _logCount = logs.length;
        _tapsToday = today.taps;
        _tapsOkToday = today.ok;
        _tagCount = tags.length;
        _pcCount = pcs.length + legacyPcs.length;
        _logsSentToday = sent;
        _savedTagCount = saved.length;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openAndReload(Widget screen) async {
    hapticMedium();
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => screen));
    _loadCounts();
  }

  /// Runs a tag exactly as a real tap would: its tag action and its
  /// CONECTR logs. Handy for testing without the sticker in hand.
  Future<void> _simulateTap() async {
    hapticMedium();
    final executor = context.read<SilentExecutor>();
    final db = context.read<DatabaseService>();
    final uids = await TagPickerSheet.show(context,
        multiSelect: false, title: 'Test a tap on…');
    if (uids == null || uids.isEmpty) return;
    final uid = uids.first;
    await executor.onTagDetected(uid, null);
    final scans = await db.getScansForTag(uid);
    if (!mounted) return;
    final last = scans.isEmpty ? null : scans.first;
    final ok = last?.success ?? false;
    final what = [
      if (last?.automationName != null) last!.automationName!,
      if (last?.branchMatched != null) last!.branchMatched!,
    ].join(' · ');
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok
          ? (what.isEmpty ? 'Tap ran' : what)
          : (last?.errorMessage == 'No automation'
              ? 'Nothing is set up on this tag yet'
              : 'Didn\'t work: ${last?.errorMessage ?? 'unknown error'}')),
      backgroundColor: ok
          ? AppColors.success.withValues(alpha: 0.25)
          : AppColors.surfaceHigh,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      margin: const EdgeInsets.all(16),
    ));
    _loadCounts();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            const SizedBox(height: 16),
            _buildTabBar(),
            const SizedBox(height: 14),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildSmartNfcTab(),
                  const NfcWriterScreen(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Header ──────────────────────────────────────────────────────────────

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 16, 0),
      child: Row(
        children: [
          ShaderMask(
            shaderCallback: (b) => const LinearGradient(
              colors: [AppColors.accentWhite, AppColors.nfcGlow],
            ).createShader(b),
            child: const Text('ORBTR',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5)),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: AppColors.surfaceHigh,
              borderRadius: BorderRadius.circular(6),
            ),
            child: const Text('Tags · Devices',
                style: TextStyle(
                    color: AppColors.textTertiary,
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0.5)),
          ),
          const Spacer(),
          Consumer<PcConnectionService>(builder: (_, pc, _) {
            return AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: pc.isConnected
                    ? AppColors.success.withValues(alpha: 0.1)
                    : AppColors.surfaceHigh,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: pc.isConnected
                      ? AppColors.success.withValues(alpha: 0.3)
                      : AppColors.border,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6, height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: pc.isConnected
                          ? AppColors.success
                          : AppColors.textTertiary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.desktop_windows_rounded,
                      size: 14,
                      color: pc.isConnected
                          ? AppColors.success
                          : AppColors.textTertiary),
                ],
              ),
            );
          }),
          const SizedBox(width: 4),
          IconButton(
            onPressed: () {
              hapticLight();
              Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const SettingsScreen()));
            },
            icon: const Icon(Icons.settings_rounded,
                size: 22, color: AppColors.textSecondary),
            style: IconButton.styleFrom(
              backgroundColor: AppColors.surfaceHigh,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );
  }

  // ── Tab bar ─────────────────────────────────────────────────────────────

  Widget _buildTabBar() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      height: 44,
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
      ),
      child: TabBar(
        controller: _tabController,
        onTap: (_) { hapticLight(); _loadCounts(); },
        indicator: BoxDecoration(
          color: AppColors.accentWhite,
          borderRadius: BorderRadius.circular(11),
        ),
        indicatorSize: TabBarIndicatorSize.tab,
        indicatorPadding: const EdgeInsets.all(3),
        labelColor: Colors.black,
        unselectedLabelColor: AppColors.textSecondary,
        labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        unselectedLabelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
        dividerColor: Colors.transparent,
        splashFactory: NoSplash.splashFactory,
        tabs: const [
          Tab(text: 'Smart NFC'),
          Tab(text: 'NFC Writer'),
        ],
      ),
    );
  }

  // ── Smart NFC hub ───────────────────────────────────────────────────────

  Widget _buildSmartNfcTab() {
    if (_loading) {
      return const Center(
          child: CircularProgressIndicator(
              color: AppColors.nfcGlow, strokeWidth: 2.5));
    }
    return RefreshIndicator(
      onRefresh: _loadCounts,
      color: AppColors.nfcGlow,
      backgroundColor: AppColors.surfaceHigh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: [
          _buildTodayStrip(),
          const SizedBox(height: 14),
          _buildCategoryCard(
            icon: Icons.document_scanner_rounded,
            gradient: const [Color(0xFF00B0FF), Color(0xFF8B5CF6)],
            title: 'NFC toolkit',
            subtitle: 'Read, copy, erase and lock tags, keep saved tags',
            count: _savedTagCount,
            countLabel: 'saved',
            onTap: () => _openAndReload(const TagToolkitScreen()),
          ),
          const SizedBox(height: 12),
          _buildConectrHero(),
          const SizedBox(height: 12),
          _buildCategoryCard(
            icon: Icons.nfc_rounded,
            gradient: const [Color(0xFF3B82F6), Color(0xFF8B5CF6)],
            title: 'My tags',
            subtitle: 'Tell PLANR, log to XPENC / FITNS, or run an action',
            count: _tagCount,
            countLabel: _tagCount == 1 ? 'tag' : 'tags',
            onTap: () => _openAndReload(const TagManagerScreen()),
          ),
          const SizedBox(height: 12),
          _buildCategoryCard(
            icon: Icons.devices_rounded,
            gradient: const [Color(0xFF00B0FF), Color(0xFF22D3EE)],
            title: 'Devices',
            subtitle: 'Pair your computers to run actions on them',
            count: _pcCount,
            countLabel: 'paired',
            onTap: () => _openAndReload(const DevicesScreen()),
          ),
          const SizedBox(height: 18),
          _buildSimulateTapButton(),
          const SizedBox(height: 18),
          _buildInfoFooter(),
        ],
      ),
    );
  }

  /// Today at a glance: taps, how many worked, logs sent.
  Widget _buildTodayStrip() {
    Widget stat(String value, String label, Color color) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value,
                  style: TextStyle(
                      color: color,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5)),
              const SizedBox(height: 2),
              Text(label,
                  style: const TextStyle(
                      color: AppColors.textTertiary, fontSize: 11.5)),
            ],
          ),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          stat('$_tapsToday', 'taps today', AppColors.textPrimary),
          stat(
              _tapsToday == 0 ? '—' : '$_tapsOkToday/$_tapsToday',
              'worked',
              _tapsOkToday == _tapsToday
                  ? AppColors.success
                  : AppColors.warning),
          stat(_logCount == 0 ? '—' : '$_logsSentToday',
              'logs sent', AppColors.accentGreen),
        ],
      ),
    );
  }

  /// CONECTR logs: the headline feature, tags that log into XPENC / FITNS.
  Widget _buildConectrHero() {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () => _openAndReload(const ConectrLogsScreen()),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: const LinearGradient(
              colors: [Color(0xFF0F2A22), Color(0xFF101828), Color(0xFF241433)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: const Text('CONECTR',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1)),
                  ),
                  const SizedBox(width: 8),
                  const Text('NEW',
                      style: TextStyle(
                          color: AppColors.accentGreen,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1)),
                  const Spacer(),
                  Text(
                    '$_logCount ${_logCount == 1 ? 'log' : 'logs'}',
                    style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text('Tap a tag, log it everywhere',
                  style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4)),
              const SizedBox(height: 6),
              const Text(
                'One sticker on your mug logs ₹15 in XPENC and 100 kcal in '
                'FITNS. You accept each entry in the app.',
                style: TextStyle(
                    color: AppColors.textSecondary, fontSize: 13, height: 1.45),
              ),
              const SizedBox(height: 14),
              const Row(
                children: [
                  _AppPill(label: 'XPENC · money', color: AppColors.accentGreen),
                  SizedBox(width: 8),
                  _AppPill(
                      label: 'FITNS · food & water',
                      color: AppColors.accentOrange),
                  Spacer(),
                  Icon(Icons.arrow_forward_rounded,
                      color: AppColors.textSecondary, size: 18),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryCard({
    required IconData icon,
    required List<Color> gradient,
    required String title,
    required String subtitle,
    required int count,
    required String countLabel,
    String? extra,
    required VoidCallback onTap,
  }) {
    final accent = gradient.first;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: accent.withValues(alpha: 0.15)),
          ),
          child: Row(
            children: [
              Container(
                width: 56, height: 56,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: gradient,
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.35),
                      blurRadius: 16,
                      spreadRadius: -2,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Icon(icon, size: 28, color: Colors.white),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(title,
                            style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3)),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '$count $countLabel',
                            style: TextStyle(
                                color: accent,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.3),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(subtitle,
                        style: const TextStyle(
                            color: AppColors.textTertiary,
                            fontSize: 12.5,
                            height: 1.4)),
                    if (extra != null) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(Icons.check_circle_rounded, size: 12, color: accent),
                          const SizedBox(width: 4),
                          Text(extra,
                              style: TextStyle(
                                  color: accent,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Icon(Icons.arrow_forward_ios_rounded,
                  size: 16, color: accent.withValues(alpha: 0.7)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSimulateTapButton() {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: _simulateTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: AppColors.nfcGlow.withValues(alpha: 0.35),
              width: 1.2,
              style: BorderStyle.solid,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 40, height: 40,
                decoration: BoxDecoration(
                  color: AppColors.nfcGlow.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.touch_app_rounded,
                    size: 22, color: AppColors.nfcGlow),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Test a tag',
                        style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w700)),
                    SizedBox(height: 2),
                    Text('Run a saved tag without the sticker',
                        style: TextStyle(
                            color: AppColors.textTertiary, fontSize: 11.5)),
                  ],
                ),
              ),
              const Icon(Icons.arrow_forward_rounded,
                  size: 16, color: AppColors.nfcGlow),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInfoFooter() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline_rounded,
              size: 16, color: AppColors.textTertiary),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Schedules, routines and reminders live in PLANR. A tag here '
              'can start a PLANR routine with a tap.',
              style: TextStyle(
                  color: AppColors.textTertiary, fontSize: 12, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}

class _AppPill extends StatelessWidget {
  const _AppPill({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Text(label,
            style: TextStyle(
                color: color, fontSize: 11, fontWeight: FontWeight.w700)),
      );
}
