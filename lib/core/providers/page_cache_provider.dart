import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/providers/auth_provider.dart';
import '../database/app_database.dart';
import '../network/api_client.dart';
import '../network/api_endpoints.dart';
import '../services/scan_analytics_service.dart';

typedef IstPeriod = ({String dayKey, String monthKey});

IstPeriod currentIstPeriod([DateTime? now]) {
  final effective = now ?? DateTime.now();
  return (
    dayKey: ScanAnalyticsService.istDayKey(effective),
    monthKey: ScanAnalyticsService.istMonthKey(effective),
  );
}

final activePeriodProvider = StateProvider<IstPeriod>((ref) => currentIstPeriod());

/// Checks whether the IST calendar day or month has rolled over since the last
/// check. When a rollover occurs, updates [activePeriodProvider] and resets any
/// period-sensitive caches so Today / Month / Unique counters never carry over.
void checkAndSyncPeriodRollover(WidgetRef ref) {
  final current = currentIstPeriod();
  final prev = ref.read(activePeriodProvider);
  if (prev.dayKey != current.dayKey || prev.monthKey != current.monthKey) {
    ref.read(activePeriodProvider.notifier).state = current;
    ref.read(adminScanActivityCacheProvider.notifier).state = null;
    ref.invalidate(homeStatsProvider);
    ref.invalidate(adminOverviewProvider);
  }
}

/// Persistent SQLite-backed scan summary for the signed-in employee.
/// Survives tab navigation without spinner flicker and recomputes cleanly on
/// new scan events or IST day/month rollover.
final homeStatsProvider = FutureProvider<ScanStatsSnapshot>((ref) async {
  final employeeId = ref.watch(authNotifierProvider.select((s) => s.user?.employeeId));
  ref.watch(activePeriodProvider);
  ref.watch(scanStatsEpochProvider);
  final service = ref.watch(scanAnalyticsServiceProvider);
  return service.getLocalStatsSnapshot(employeeId: employeeId);
});

/// Persistent Admin dashboard overview KPIs (survives tab navigation cleanly;
/// invalidated explicitly on pull-to-refresh or IST day/month rollover).
final adminOverviewProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  final userId = ref.watch(authNotifierProvider.select((s) => s.user?.id));
  if (userId == null) return const {};
  final period = ref.watch(activePeriodProvider);
  final api = ref.watch(apiClientProvider);

  Future<Map<String, dynamic>> safeGet(String path, [Map<String, dynamic>? query]) async {
    try {
      return await api.get(path, queryParams: query);
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  final results = await Future.wait([
    safeGet(ApiEndpoints.scanReport),
    safeGet(ApiEndpoints.usersPresence),
    safeGet(ApiEndpoints.users, {'limit': 1}),
  ]);

  final scanRaw = results[0]['data'] as Map<String, dynamic>? ?? results[0];
  final presenceRaw = results[1]['data'] as Map<String, dynamic>? ?? results[1];
  final usersRes = results[2];

  final usersData = usersRes['data'];
  final usersTotalFromData = usersData is Map ? (usersData['total'] as num?)?.toInt() : null;
  final usersItemsLen = usersData is Map
      ? ((usersData['items'] as List?)?.length ?? 0)
      : (usersData is List ? usersData.length : 0);
  final pagination = usersRes['pagination'] as Map<String, dynamic>? ?? const {};
  final totalUsers = (presenceRaw['total'] as num?)?.toInt() ??
      usersTotalFromData ??
      (pagination['total'] as num?)?.toInt() ??
      usersItemsLen;
  final onlineNow = (presenceRaw['onlineNow'] as num?)?.toInt() ??
      ((presenceRaw['online_users'] as List?)?.length ?? 0);

  return {
    'scan': scanRaw,
    'totalUsers': totalUsers,
    'onlineNow': onlineNow,
    'dayKey': period.dayKey,
    'monthKey': period.monthKey,
  };
});

final latestNoticeProvider = StreamProvider<Announcement?>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.announcements)
        ..orderBy([
          (t) => OrderingTerm.desc(t.isPinned),
          (t) => OrderingTerm.desc(t.publishedAt),
        ])
        ..limit(1))
      .watchSingleOrNull();
});

final inventoryMetaStreamProvider = StreamProvider<InventoryMeta?>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return db.select(db.inventoryMetas).watchSingleOrNull();
});

class PartsMasterPageCache {
  final List<PartsMasterData> items;
  final int page;
  final int total;
  final int totalPages;
  final String query;
  final String searchField;
  final String sortField;
  final String sortOrder;
  final bool isOfflineFallback;
  final DateTime syncedAt;

  const PartsMasterPageCache({
    required this.items,
    required this.page,
    required this.total,
    required this.totalPages,
    required this.query,
    required this.searchField,
    required this.sortField,
    required this.sortOrder,
    required this.isOfflineFallback,
    required this.syncedAt,
  });

  bool matches({
    required int page,
    required String query,
    required String searchField,
    required String sortField,
    required String sortOrder,
  }) {
    return this.page == page &&
        this.query == query &&
        this.searchField == searchField &&
        this.sortField == sortField &&
        this.sortOrder == sortOrder;
  }
}

final partsMasterCacheProvider = StateProvider<PartsMasterPageCache?>((ref) => null);

class NoticesCache {
  final List<Announcement> items;
  final DateTime syncedAt;

  const NoticesCache({required this.items, required this.syncedAt});
}

final noticesCacheProvider = StateProvider<NoticesCache?>((ref) => null);

class AttendanceMonthCache {
  final Map<String, AttendanceSelfRecord> records;
  final DateTime syncedAt;

  const AttendanceMonthCache({required this.records, required this.syncedAt});
}

final attendanceMonthCacheProvider = StateProvider<Map<String, AttendanceMonthCache>>((ref) => const {});

class AdminEmployeesCache {
  final List<Map<String, dynamic>> users;
  final Set<String> onlineIds;
  final DateTime syncedAt;

  const AdminEmployeesCache({
    required this.users,
    required this.onlineIds,
    required this.syncedAt,
  });
}

final adminEmployeesCacheProvider = StateProvider<AdminEmployeesCache?>((ref) => null);

class AdminScanActivityCache {
  final Map<String, dynamic> report;
  final List<Map<String, dynamic>> onlineUsers;
  final String? infoBanner;
  final String dayKey;
  final String monthKey;
  final DateTime syncedAt;

  const AdminScanActivityCache({
    required this.report,
    required this.onlineUsers,
    required this.infoBanner,
    required this.dayKey,
    required this.monthKey,
    required this.syncedAt,
  });
}

final adminScanActivityCacheProvider = StateProvider<AdminScanActivityCache?>((ref) => null);

class AdminAnnouncementsCache {
  final List<Map<String, dynamic>> items;
  final DateTime syncedAt;

  const AdminAnnouncementsCache({required this.items, required this.syncedAt});
}

final adminAnnouncementsCacheProvider = StateProvider<AdminAnnouncementsCache?>((ref) => null);

/// Resets in-memory page caches cleanly on logout so switching users never shows
/// stale records from a prior account.
void clearAllPageCaches(Ref ref) {
  ref.read(partsMasterCacheProvider.notifier).state = null;
  ref.read(noticesCacheProvider.notifier).state = null;
  ref.read(attendanceMonthCacheProvider.notifier).state = const {};
  ref.read(adminEmployeesCacheProvider.notifier).state = null;
  ref.read(adminScanActivityCacheProvider.notifier).state = null;
  ref.read(adminAnnouncementsCacheProvider.notifier).state = null;
}
