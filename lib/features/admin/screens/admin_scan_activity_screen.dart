import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers/page_cache_provider.dart';

class AdminScanActivityScreen extends ConsumerStatefulWidget {
  const AdminScanActivityScreen({super.key});

  @override
  ConsumerState<AdminScanActivityScreen> createState() => _AdminScanActivityScreenState();
}

class _AdminScanActivityScreenState extends ConsumerState<AdminScanActivityScreen>
    with WidgetsBindingObserver {
  bool _loading = true;
  String? _infoBanner;
  Map<String, dynamic> _report = const {};
  List<Map<String, dynamic>> _onlineUsers = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final period = currentIstPeriod();
    final cached = ref.read(adminScanActivityCacheProvider);
    if (cached != null && cached.dayKey == period.dayKey && cached.monthKey == period.monthKey) {
      _report = cached.report;
      _onlineUsers = cached.onlineUsers;
      _infoBanner = cached.infoBanner;
      _loading = false;
      if (DateTime.now().difference(cached.syncedAt) >= const Duration(seconds: 60)) {
        _loadData(silent: true);
      }
    } else {
      _loadData();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      final period = currentIstPeriod();
      final cached = ref.read(adminScanActivityCacheProvider);
      if (cached == null || cached.dayKey != period.dayKey || cached.monthKey != period.monthKey) {
        checkAndSyncPeriodRollover(ref);
        _loadData();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _loadData({bool silent = false}) async {
    if (!silent || _report.isEmpty) {
      setState(() {
        _loading = true;
        _infoBanner = null;
      });
    }

    final api = ref.read(apiClientProvider);
    final period = currentIstPeriod();
    Map<String, dynamic> reportData = {};
    List<Map<String, dynamic>> onlineRaw = [];
    String? banner;

    try {
      final res = await api.get(ApiEndpoints.scanReport);
      reportData = Map<String, dynamic>.from(res['data'] as Map? ?? res);
    } catch (e) {
      if (e.toString().contains('Route not found') || e.toString().contains('404')) {
        banner = 'Scan analytics routes are awaiting wms-backend V2 deploy on the server.';
      } else {
        banner = 'Could not load scan metrics: $e';
      }
    }

    try {
      final pres = await api.get(ApiEndpoints.usersPresence);
      final presenceData = Map<String, dynamic>.from(pres['data'] as Map? ?? pres);
      onlineRaw = (presenceData['online_users'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {}

    if (reportData.isNotEmpty) {
      ref.read(adminScanActivityCacheProvider.notifier).state = AdminScanActivityCache(
        report: reportData,
        onlineUsers: onlineRaw,
        infoBanner: banner,
        dayKey: period.dayKey,
        monthKey: period.monthKey,
        syncedAt: DateTime.now(),
      );
    }

    if (!mounted) return;
    setState(() {
      if (reportData.isNotEmpty) _report = reportData;
      _onlineUsers = onlineRaw;
      _infoBanner = banner;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final kpis = (_report['kpis'] as Map?)?.cast<String, dynamic>() ?? const {};
    final topEmployees = (_report['scans_by_employee'] as List? ?? _report['by_employee'] as List? ?? [])
        .whereType<Map>()
        .toList();
    final topParts = (_report['scans_by_part'] as List? ?? _report['top_parts'] as List? ?? [])
        .whereType<Map>()
        .toList();

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    return RefreshIndicator(
      onRefresh: _loadData,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
        children: [
          if (_infoBanner != null)
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.adaptiveTint(context, AppColors.warningLight, AppColors.warning),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline_rounded, color: AppColors.warning, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _infoBanner!,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              Expanded(
                child: _KpiCard(
                  label: 'Online Now',
                  value: '${_onlineUsers.length}',
                  icon: Icons.wifi_tethering_rounded,
                  color: AppColors.success,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _KpiCard(
                  label: 'Today Scans',
                  value: '${kpis['today_scans'] ?? 0}',
                  icon: Icons.qr_code_scanner_rounded,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _KpiCard(
                  label: 'Month Scans',
                  value: '${kpis['monthly_scans'] ?? 0}',
                  icon: Icons.calendar_month_rounded,
                  color: AppColors.cardBlueDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            'Currently Active (${_onlineUsers.length})',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 8),
          if (_onlineUsers.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text('No users active in the last 5 minutes.'),
              ),
            )
          else
            ..._onlineUsers.map(
              (u) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: AppColors.adaptiveTint(context, AppColors.successLight, AppColors.success),
                    child: const Icon(Icons.person_rounded, color: AppColors.success),
                  ),
                  title: Text('${u['name'] ?? ''} (${u['employee_id'] ?? ''})'),
                  subtitle: Text(
                    '${(u['role'] ?? '').toString().toUpperCase()} • ${u['last_device_platform'] ?? 'Mobile'}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: const Icon(Icons.circle, color: AppColors.success, size: 12),
                ),
              ),
            ),
          const SizedBox(height: 16),
          const Text(
            'Top Scanners',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 8),
          if (topEmployees.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text('No scan activity recorded yet.'),
              ),
            )
          else
            ...topEmployees.take(10).map(
                  (e) => ListTile(
                    dense: true,
                    title: Text('${e['employee_id'] ?? e['employee_name'] ?? e['_id'] ?? 'Unknown'}'),
                    trailing: Text(
                      '${e['scans'] ?? e['total_scans'] ?? 0} scans',
                      style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.primary),
                    ),
                  ),
                ),
          const SizedBox(height: 16),
          const Text(
            'Most Scanned Parts',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 8),
          if (topParts.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text('No part scan breakdown available yet.'),
              ),
            )
          else
            ...topParts.take(10).map(
                  (p) => ListTile(
                    dense: true,
                    title: Text(
                      (p['part_no'] ?? p['_id'] ?? '').toString().toUpperCase(),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    trailing: Text('${p['scans'] ?? p['count'] ?? 0}x'),
                  ),
                ),
        ],
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _KpiCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(height: 6),
          Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: color)),
          Text(label, style: const TextStyle(fontSize: 11)),
        ],
      ),
    );
  }
}
