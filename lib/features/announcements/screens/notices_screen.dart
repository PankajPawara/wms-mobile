import 'dart:async';
import 'dart:convert';
import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/database/app_database.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers/page_cache_provider.dart';
import '../../../shared/utils/communication_styles.dart';
import '../../../shared/widgets/sync_progress_dialog.dart';
import '../../auth/providers/auth_provider.dart';
import '../../notifications/providers/notification_provider.dart';
import '../../settings/repositories/inventory_repository.dart';

class NoticesScreen extends ConsumerStatefulWidget {
  final String? initialNoticeId;
  const NoticesScreen({super.key, this.initialNoticeId});

  @override
  ConsumerState<NoticesScreen> createState() => _NoticesScreenState();
}

class _NoticesScreenState extends ConsumerState<NoticesScreen> {
  String _selectedCategory = 'all';
  bool _unreadOnly = false;
  String _sortBy = 'newest'; // 'newest' | 'priority'
  String _searchQuery = '';
  bool _isLoading = true;
  String? _error;
  List<Announcement> _items = [];
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final cached = ref.read(noticesCacheProvider);
    if (cached != null) {
      _items = cached.items;
      _isLoading = false;
      if (DateTime.now().difference(cached.syncedAt) >= const Duration(seconds: 45)) {
        _loadNotices(silent: true);
      }
    } else {
      _loadNotices();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _flushOfflineReadQueue(AppDatabase db) async {
    final pendingReads = await (db.select(db.syncQueues)
          ..where((t) => t.entityType.equals('comm_read') & t.status.equals('pending')))
        .get();
    if (pendingReads.isEmpty) return;

    final batchItems = <Map<String, dynamic>>[];
    final queueIds = <int>[];
    for (final q in pendingReads) {
      try {
        final decoded = jsonDecode(q.payload) as Map<String, dynamic>;
        batchItems.add({'source': decoded['source'] ?? 'communication', 'id': decoded['id'] ?? q.entityId});
        queueIds.add(q.id);
      } catch (_) {}
    }

    if (batchItems.isNotEmpty) {
      try {
        await ref.read(apiClientProvider).post(
          ApiEndpoints.communicationsReadBatch,
          data: {'items': batchItems},
        );
        await (db.delete(db.syncQueues)..where((t) => t.id.isIn(queueIds))).go();
      } catch (_) {
        // Retry next time online
      }
    }
  }

  Future<void> _loadNotices({bool silent = false}) async {
    final db = ref.read(appDatabaseProvider);
    if (!silent) {
      final cached = await (db.select(db.announcements)
            ..orderBy([
              (t) => OrderingTerm.desc(t.isPinned),
              (t) => OrderingTerm.desc(t.publishedAt),
            ]))
          .get();
      if (mounted && cached.isNotEmpty) {
        setState(() {
          _items = cached;
          _isLoading = false;
        });
      }
    }

    try {
      await _flushOfflineReadQueue(db);

      final res = await ref.read(apiClientProvider).get(
            ApiEndpoints.communications,
            queryParams: {'limit': 80},
          );
      final rawList = (res['data']?['items'] as List<dynamic>?) ?? [];

      // Keep local unread/read state for any offline-pending read receipts
      final pendingReads = await (db.select(db.syncQueues)
            ..where((t) => t.entityType.equals('comm_read') & t.status.equals('pending')))
          .get();
      final pendingReadIds = pendingReads.map((e) => e.entityId).toSet();

      await db.transaction(() async {
        await db.delete(db.announcements).go();
        for (final raw in rawList) {
          final m = raw as Map<String, dynamic>;
          final id = (m['id'] ?? m['_id'] ?? '').toString();
          if (id.isEmpty) continue;
          final isRead = m['is_read'] == true || pendingReadIds.contains(id);

          await db.into(db.announcements).insertOnConflictUpdate(
                AnnouncementsCompanion.insert(
                  id: id,
                  title: (m['title'] ?? '').toString(),
                  body: (m['body'] ?? '').toString(),
                  category: Value((m['category'] ?? 'announcement').toString()),
                  priority: Value((m['priority'] ?? 'normal').toString()),
                  isPinned: Value(m['is_pinned'] == true),
                  isRead: Value(isRead),
                  publisherName: Value((m['sender_name'] ?? 'Admin').toString()),
                  publishedAt: (m['published_at'] ?? m['createdAt'] ?? DateTime.now().toIso8601String()).toString(),
                  sourceType: Value((m['source'] ?? 'communication').toString()),
                  visibility: Value((m['visibility'] ?? 'public').toString()),
                  recipientName: Value(m['recipient_name']?.toString()),
                  expiresAt: Value(m['expires_at']?.toString()),
                  eventStartAt: Value(m['event_start_at']?.toString()),
                  eventEndAt: Value(m['event_end_at']?.toString()),
                  requestCode: Value(m['request_code']?.toString()),
                  requestStatus: Value(m['request_status']?.toString()),
                  requestType: Value(m['request_type']?.toString()),
                  attendanceDate: Value(m['attendance_date']?.toString()),
                  responsesJson: Value(jsonEncode(m['responses'] ?? const [])),
                  metadataJson: Value(jsonEncode(m['metadata'] ?? const {})),
                ),
              );
        }
      });

      final fresh = await (db.select(db.announcements)
            ..orderBy([
              (t) => OrderingTerm.desc(t.isPinned),
              (t) => OrderingTerm.desc(t.publishedAt),
            ]))
          .get();

      ref.read(noticesCacheProvider.notifier).state = NoticesCache(
        items: fresh,
        syncedAt: DateTime.now(),
      );

      unawaited(ref.read(notificationNotifierProvider.notifier).refresh());

      if (mounted) {
        setState(() {
          _items = fresh;
          _isLoading = false;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          if (_items.isEmpty) _error = 'Offline — saved items will appear here when synced.';
        });
      }
    }
  }

  Future<void> _markItemRead(Announcement item) async {
    if (item.isRead) return;
    final db = ref.read(appDatabaseProvider);

    await (db.update(db.announcements)..where((t) => t.id.equals(item.id))).write(
      const AnnouncementsCompanion(isRead: Value(true)),
    );

    final updatedList = _items.map((a) => a.id == item.id ? a.copyWith(isRead: true) : a).toList();
    ref.read(noticesCacheProvider.notifier).state = NoticesCache(
      items: updatedList,
      syncedAt: ref.read(noticesCacheProvider)?.syncedAt ?? DateTime.now(),
    );

    if (mounted) {
      setState(() => _items = updatedList);
    }

    try {
      await ref.read(apiClientProvider).post(
            ApiEndpoints.communicationRead(item.sourceType, item.id),
          );
      unawaited(ref.read(notificationNotifierProvider.notifier).refresh());
    } catch (_) {
      // Queue read state offline to sync cleanly when online
      await db.into(db.syncQueues).insert(
            SyncQueuesCompanion.insert(
              entityType: 'comm_read',
              entityId: item.id,
              operation: 'mark_read',
              payload: jsonEncode({'source': item.sourceType, 'id': item.id}),
              createdAt: DateTime.now().toUtc().toIso8601String(),
            ),
          );
    }
  }

  Future<void> _openDetail(Announcement item) async {
    unawaited(_markItemRead(item));

    if (!mounted) return;
    final isAdmin = ref.read(authNotifierProvider).user?.isAdminOrAbove ?? false;
    final isRequest = item.sourceType == 'request' || item.category == 'request';
    final responses = _parseResponses(item.responsesJson);

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => _CommunicationDetailSheet(
        item: item,
        isAdmin: isAdmin,
        isRequest: isRequest,
        responses: responses,
        formattedDate: _formatDate(item.publishedAt),
        formatEventDate: _formatDate,
        onReplySubmitted: () {
          if (ctx.mounted) Navigator.pop(ctx);
          _loadNotices(silent: true);
        },
        onDownloadUpdate: () {
          Navigator.pop(ctx);
          SyncProgressDialog.show(
            context,
            (onProgress) => ref.read(inventoryRepositoryProvider).syncInventory(
                  force: true,
                  skipCheck: false,
                  onProgress: onProgress,
                ),
            title: 'Downloading File',
            successMessage: 'File Downloaded Successfully!',
            errorMessage: 'Download Failed',
          );
        },
        onOpenPartSearch: () {
          Navigator.pop(ctx);
          context.push('/manual-search');
        },
        onSubmitReply: (msg, nextStatus) async {
          await ref.read(apiClientProvider).post(
            ApiEndpoints.requestRespond(item.id),
            data: {'message': msg, 'status': nextStatus},
          );
        },
      ),
    );
  }

  List<Map<String, dynamic>> _parseResponses(String jsonStr) {
    try {
      final decoded = jsonDecode(jsonStr);
      if (decoded is List) {
        return decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
    } catch (_) {}
    return const [];
  }

  Widget _categoryBadge(String category) {
    final style = CommunicationStyles.category(category);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.adaptiveTint(context, style.lightBg, style.color),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(style.icon, size: 13.5, color: style.color),
          const SizedBox(width: 4),
          Text(style.label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: style.color)),
        ],
      ),
    );
  }

  Widget _priorityBadge(String priority) {
    final style = CommunicationStyles.priority(priority);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.adaptiveTint(context, style.lightBg, style.color),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(style.icon, size: 12, color: style.color),
          const SizedBox(width: 3),
          Text(style.label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: style.color)),
        ],
      ),
    );
  }

  String _formatDate(String iso) {
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return iso;
    return DateFormat('dd/MM/yyyy hh:mm a').format(dt);
  }

  int _priorityRank(String p) => switch (p) {
        'urgent' => 4,
        'high' || 'important' => 3,
        'normal' => 2,
        _ => 1,
      };

  @override
  Widget build(BuildContext context) {
    final isAdmin = ref.watch(authNotifierProvider).user?.isAdminOrAbove ?? false;
    final unreadCount = _items.where((i) => !i.isRead).length;

    final q = _searchQuery.trim().toLowerCase();
    final filtered = _items.where((item) {
      if (_selectedCategory != 'all') {
        final normCat = CommunicationStyles.category(item.category).key;
        if (normCat != _selectedCategory) return false;
      }
      if (_unreadOnly && item.isRead) return false;
      if (q.isNotEmpty) {
        final matchesText = item.title.toLowerCase().contains(q) ||
            item.body.toLowerCase().contains(q) ||
            item.publisherName.toLowerCase().contains(q) ||
            (item.requestCode ?? '').toLowerCase().contains(q);
        if (!matchesText) return false;
      }
      return true;
    }).toList();

    filtered.sort((a, b) {
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      if (_sortBy == 'priority') {
        final diff = _priorityRank(b.priority).compareTo(_priorityRank(a.priority));
        if (diff != 0) return diff;
      }
      return b.publishedAt.compareTo(a.publishedAt);
    });

    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Stack(
        children: [
          Column(
            children: [
              // Search + Unread / Sort controls
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 40,
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: (v) => setState(() => _searchQuery = v),
                          decoration: InputDecoration(
                            hintText: 'Search notices, updates, requests...',
                            hintStyle: const TextStyle(fontSize: 13),
                            prefixIcon: const Icon(Icons.search_rounded, size: 18),
                            suffixIcon: _searchQuery.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.close, size: 16),
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      setState(() => _searchQuery = '');
                                    },
                                  )
                                : null,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      selected: _unreadOnly,
                      label: Text(unreadCount > 0 ? 'Unread ($unreadCount)' : 'Unread', style: const TextStyle(fontSize: 11.5)),
                      onSelected: (v) => setState(() => _unreadOnly = v),
                      visualDensity: VisualDensity.compact,
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: _sortBy == 'newest' ? 'Sort by priority' : 'Sort by newest',
                      icon: Icon(_sortBy == 'priority' ? Icons.priority_high_rounded : Icons.sort_rounded, size: 20),
                      onPressed: () => setState(() => _sortBy = _sortBy == 'newest' ? 'priority' : 'newest'),
                    ),
                  ],
                ),
              ),

              // Unified Category Filter Chips
              SizedBox(
                height: 46,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Row(
                    children: [
                      for (final c in const [
                        ('all', 'All'),
                        ('announcement', 'Announcement'),
                        ('notice', 'Notice'),
                        ('update', 'Update'),
                        ('event', 'Event'),
                        ('request', 'Request'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(c.$2, style: const TextStyle(fontSize: 12)),
                            selected: _selectedCategory == c.$1,
                            onSelected: (_) => setState(() => _selectedCategory = c.$1),
                          ),
                        ),
                    ],
                  ),
                ),
              ),

              Expanded(
                child: _isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null && filtered.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(_error!, textAlign: TextAlign.center),
                                  const SizedBox(height: 12),
                                  OutlinedButton.icon(
                                    onPressed: _loadNotices,
                                    icon: const Icon(Icons.refresh_rounded),
                                    label: const Text('Retry'),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : filtered.isEmpty
                            ? RefreshIndicator(
                                onRefresh: () => _loadNotices(silent: false),
                                child: ListView(
                                  children: [
                                    SizedBox(height: MediaQuery.of(context).size.height * 0.2),
                                    Icon(Icons.inbox_outlined, size: 52, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                    const SizedBox(height: 12),
                                    const Center(child: Text('No communications matching filter')),
                                  ],
                                ),
                              )
                            : RefreshIndicator(
                                onRefresh: () => _loadNotices(silent: false),
                                child: ListView.separated(
                                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                                  itemCount: filtered.length,
                                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                                  itemBuilder: (context, index) {
                                    final item = filtered[index];
                                    final reqSt = item.requestStatus != null
                                        ? CommunicationStyles.requestStatus(item.requestStatus)
                                        : null;
                                    return InkWell(
                                      borderRadius: BorderRadius.circular(14),
                                      onTap: () => _openDetail(item),
                                      child: Container(
                                        padding: const EdgeInsets.all(14),
                                        decoration: BoxDecoration(
                                          color: Theme.of(context).colorScheme.surface,
                                          borderRadius: BorderRadius.circular(14),
                                          border: Border.all(
                                            color: item.isPinned
                                                ? AppColors.primary.withValues(alpha: 0.45)
                                                : Theme.of(context).colorScheme.outlineVariant,
                                          ),
                                        ),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 4,
                                              crossAxisAlignment: WrapCrossAlignment.center,
                                              children: [
                                                if (!item.isRead)
                                                  Container(
                                                    width: 8,
                                                    height: 8,
                                                    decoration: const BoxDecoration(
                                                      color: AppColors.primary,
                                                      shape: BoxShape.circle,
                                                    ),
                                                  ),
                                                _categoryBadge(item.category),
                                                _priorityBadge(item.priority),
                                                if (reqSt != null)
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                                    decoration: BoxDecoration(
                                                      color: AppColors.adaptiveTint(context, reqSt.$2.withValues(alpha: 0.14), reqSt.$2),
                                                      borderRadius: BorderRadius.circular(8),
                                                    ),
                                                    child: Text(
                                                      reqSt.$1,
                                                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: reqSt.$2),
                                                    ),
                                                  ),
                                                if (item.visibility == 'personal')
                                                  const Icon(Icons.lock_outline_rounded, size: 14, color: Colors.grey),
                                                if (item.isPinned)
                                                  const Icon(Icons.push_pin_rounded, size: 15, color: AppColors.primary),
                                              ],
                                            ),
                                            const SizedBox(height: 8),
                                            Text(
                                              item.title,
                                              style: TextStyle(
                                                fontSize: 15,
                                                fontWeight: item.isRead ? FontWeight.w600 : FontWeight.bold,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              item.body,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 13,
                                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    item.requestCode != null && item.requestCode!.isNotEmpty
                                                        ? '${item.requestCode} · ${item.publisherName}'
                                                        : 'From ${item.publisherName}',
                                                    style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                Text(
                                                  _formatDate(item.publishedAt),
                                                  style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
              ),
            ],
          ),
          Positioned(
            right: 16,
            bottom: 16,
            child: FloatingActionButton.extended(
              onPressed: () async {
                if (isAdmin) {
                  await context.push('/admin/announcements');
                } else {
                  await context.push('/requests/new');
                }
                if (mounted) _loadNotices(silent: true);
              },
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              icon: Icon(isAdmin ? Icons.add : Icons.add_comment_rounded),
              label: Text(isAdmin ? 'Compose' : 'Request Admin'),
            ),
          ),
        ],
      ),
    );
  }
}

class _CommunicationDetailSheet extends StatefulWidget {
  final Announcement item;
  final bool isAdmin;
  final bool isRequest;
  final List<Map<String, dynamic>> responses;
  final String formattedDate;
  final String Function(String) formatEventDate;
  final VoidCallback onReplySubmitted;
  final VoidCallback onDownloadUpdate;
  final VoidCallback onOpenPartSearch;
  final Future<void> Function(String msg, String nextStatus) onSubmitReply;

  const _CommunicationDetailSheet({
    required this.item,
    required this.isAdmin,
    required this.isRequest,
    required this.responses,
    required this.formattedDate,
    required this.formatEventDate,
    required this.onReplySubmitted,
    required this.onDownloadUpdate,
    required this.onOpenPartSearch,
    required this.onSubmitReply,
  });

  @override
  State<_CommunicationDetailSheet> createState() => _CommunicationDetailSheetState();
}

class _CommunicationDetailSheetState extends State<_CommunicationDetailSheet> {
  final _replyCtrl = TextEditingController();
  String _nextStatus = 'responded';
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    if (widget.item.requestStatus != null && widget.item.requestStatus!.isNotEmpty) {
      _nextStatus = widget.item.requestStatus == 'new' ? 'responded' : widget.item.requestStatus!;
    }
  }

  @override
  void dispose() {
    _replyCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final catStyle = CommunicationStyles.category(widget.item.category);
    final prioStyle = CommunicationStyles.priority(widget.item.priority);
    final colorScheme = Theme.of(context).colorScheme;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: widget.isRequest ? 0.78 : 0.58,
      minChildSize: 0.4,
      maxChildSize: 0.94,
      builder: (ctx, scrollCtrl) => SingleChildScrollView(
        controller: scrollCtrl,
        padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(ctx).viewInsets.bottom + 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.adaptiveTint(ctx, catStyle.lightBg, catStyle.color),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(catStyle.icon, size: 14, color: catStyle.color),
                      const SizedBox(width: 4),
                      Text(catStyle.label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: catStyle.color)),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.adaptiveTint(ctx, prioStyle.lightBg, prioStyle.color),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(prioStyle.icon, size: 12, color: prioStyle.color),
                      const SizedBox(width: 3),
                      Text(prioStyle.label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: prioStyle.color)),
                    ],
                  ),
                ),
                const Spacer(),
                IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
              ],
            ),
            const SizedBox(height: 8),
            Text(widget.item.title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(
              'From ${widget.item.publisherName} · ${widget.formattedDate}',
              style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
            ),
            if (widget.item.eventStartAt != null && widget.item.eventStartAt!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Event: ${widget.formatEventDate(widget.item.eventStartAt!)}${(widget.item.eventEndAt ?? '').isNotEmpty ? ' – ${widget.formatEventDate(widget.item.eventEndAt!)}' : ''}',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: catStyle.color),
              ),
            ],
            const Divider(height: 22),
            Text(widget.item.body, style: const TextStyle(fontSize: 14.5, height: 1.5)),

            if (widget.responses.isNotEmpty) ...[
              const SizedBox(height: 18),
              const Text('Response History', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 8),
              for (final r in widget.responses)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: colorScheme.outlineVariant),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            r['responder_name']?.toString() ?? 'Admin',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                          ),
                          Text(
                            widget.formatEventDate(r['created_at']?.toString() ?? ''),
                            style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(r['message']?.toString() ?? '', style: const TextStyle(fontSize: 13)),
                    ],
                  ),
                ),
            ],

            if (widget.isRequest && widget.isAdmin) ...[
              const Divider(height: 24),
              const Text('Admin Response', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _nextStatus,
                decoration: const InputDecoration(labelText: 'Status', border: OutlineInputBorder()),
                items: const [
                  DropdownMenuItem(value: 'in_review', child: Text('In Review')),
                  DropdownMenuItem(value: 'responded', child: Text('Responded')),
                  DropdownMenuItem(value: 'resolved', child: Text('Resolved')),
                  DropdownMenuItem(value: 'closed', child: Text('Closed')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _nextStatus = v);
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _replyCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Reply message',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _sending
                    ? null
                    : () async {
                        setState(() => _sending = true);
                        try {
                          await widget.onSubmitReply(_replyCtrl.text.trim(), _nextStatus);
                          widget.onReplySubmitted();
                        } finally {
                          if (mounted) setState(() => _sending = false);
                        }
                      },
                style: FilledButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
                icon: const Icon(Icons.send_rounded),
                label: Text(_sending ? 'Sending...' : 'Send Response & Update'),
              ),
            ],

            const SizedBox(height: 16),
            if (widget.item.category == 'update')
              FilledButton.icon(
                onPressed: widget.onDownloadUpdate,
                style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                icon: const Icon(Icons.download_rounded),
                label: const Text('Download Latest File'),
              )
            else if (widget.item.rawCategoryOrFallback == 'location')
              FilledButton.icon(
                onPressed: widget.onOpenPartSearch,
                style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                icon: const Icon(Icons.search_rounded),
                label: const Text('Open Part Search'),
              ),
          ],
        ),
      ),
    );
  }
}

extension on Announcement {
  String get rawCategoryOrFallback => category;
}
