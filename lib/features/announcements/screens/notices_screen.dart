import 'dart:async';
import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/database/app_database.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../shared/widgets/sync_progress_dialog.dart';
import '../../auth/providers/auth_provider.dart';
import '../../settings/repositories/inventory_repository.dart';

class NoticesScreen extends ConsumerStatefulWidget {
  final String? initialNoticeId;
  const NoticesScreen({super.key, this.initialNoticeId});

  @override
  ConsumerState<NoticesScreen> createState() => _NoticesScreenState();
}

class _NoticesScreenState extends ConsumerState<NoticesScreen> {
  String _selectedCategory = 'all';
  bool _isLoading = true;
  String? _error;
  List<Announcement> _items = [];

  @override
  void initState() {
    super.initState();
    _loadNotices();
  }

  Future<void> _loadNotices() async {
    final db = ref.read(appDatabaseProvider);
    // Load local offline cache first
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

    try {
      final res = await ref.read(apiClientProvider).get(ApiEndpoints.announcements);
      final rawList = (res['data']?['items'] as List<dynamic>?) ?? [];
      await db.transaction(() async {
        await db.delete(db.announcements).go();
        for (final raw in rawList) {
          final m = raw as Map<String, dynamic>;
          await db.into(db.announcements).insertOnConflictUpdate(
                AnnouncementsCompanion.insert(
                  id: (m['_id'] ?? '').toString(),
                  title: (m['title'] ?? '').toString(),
                  body: (m['body'] ?? '').toString(),
                  category: Value((m['category'] ?? 'announcement').toString()),
                  priority: Value((m['priority'] ?? 'normal').toString()),
                  isPinned: Value(m['is_pinned'] == true),
                  isRead: Value(m['is_read'] == true),
                  publisherName: Value((m['created_by'] is Map ? m['created_by']['name'] : 'Admin')?.toString() ?? 'Admin'),
                  publishedAt: (m['published_at'] ?? m['createdAt'] ?? DateTime.now().toIso8601String()).toString(),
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
          if (_items.isEmpty) _error = 'Offline — showing saved notices when available.';
        });
      }
    }
  }

  Future<void> _openDetail(Announcement item) async {
    // Auto-mark as read immediately on tap (per-user)
    if (!item.isRead) {
      final db = ref.read(appDatabaseProvider);
      await (db.update(db.announcements)..where((t) => t.id.equals(item.id))).write(
        const AnnouncementsCompanion(isRead: Value(true)),
      );
      if (mounted) {
        setState(() {
          _items = _items
              .map((a) => a.id == item.id
                  ? Announcement(
                      id: a.id,
                      title: a.title,
                      body: a.body,
                      category: a.category,
                      priority: a.priority,
                      isPinned: a.isPinned,
                      isRead: true,
                      publisherName: a.publisherName,
                      publishedAt: a.publishedAt,
                    )
                  : a)
              .toList();
        });
      }
      unawaited(ref.read(apiClientProvider).post(ApiEndpoints.announcementRead(item.id)).catchError((_) => <String, dynamic>{}));
    }

    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                _categoryBadge(item.category),
                const SizedBox(width: 8),
                if (item.isPinned)
                  const Chip(
                    label: Text('Pinned', style: TextStyle(fontSize: 11)),
                    visualDensity: VisualDensity.compact,
                  ),
                const Spacer(),
                IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
              ],
            ),
            const SizedBox(height: 8),
            Text(item.title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(
              'By ${item.publisherName} · ${_formatDate(item.publishedAt)}',
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const Divider(height: 24),
            Text(item.body, style: const TextStyle(fontSize: 14.5, height: 1.5)),
            const SizedBox(height: 20),
            if (item.category == 'update')
              FilledButton.icon(
                onPressed: () {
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
                style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                icon: const Icon(Icons.download_rounded),
                label: const Text('Download Latest File'),
              )
            else if (item.category == 'location')
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  context.push('/manual-search');
                },
                style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                icon: const Icon(Icons.search_rounded),
                label: const Text('Open Part Search'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _categoryBadge(String category) {
    final (IconData icon, Color color, String label) = switch (category) {
      'update' => (Icons.system_update_rounded, const Color(0xFF2563EB), 'App Update'),
      'location' => (Icons.location_on_rounded, const Color(0xFFD97706), 'Location Update'),
      'event' => (Icons.event_rounded, const Color(0xFF16A34A), 'Event'),
      _ => (Icons.campaign_rounded, AppColors.primary, 'Announcement'),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
        ],
      ),
    );
  }

  String _formatDate(String iso) {
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return '';
    return DateFormat('dd/MM/yyyy hh:mm a').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    final role = (ref.watch(authNotifierProvider).user?.role ?? 'picker').toLowerCase();
    final isAdmin = role == 'admin' || role == 'acting_admin' || role == 'developer';

    final filtered = _selectedCategory == 'all'
        ? _items
        : _items.where((i) => i.category == _selectedCategory).toList();

    return Scaffold(
      floatingActionButton: isAdmin
          ? FloatingActionButton.extended(
              onPressed: () => context.push('/admin/announcements'),
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: const Text('Manage'),
            )
          : null,
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                for (final cat in [
                  ('all', 'All'),
                  ('announcement', 'Announcement'),
                  ('update', 'Update'),
                  ('location', 'Location'),
                  ('event', 'Event'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(cat.$2),
                      selected: _selectedCategory == cat.$1,
                      onSelected: (_) => setState(() => _selectedCategory = cat.$1),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _loadNotices,
                    child: filtered.isEmpty
                        ? ListView(
                            children: [
                              const SizedBox(height: 80),
                              Icon(Icons.notifications_none_rounded, size: 56, color: Theme.of(context).colorScheme.outline),
                              const SizedBox(height: 12),
                              Text(
                                _error ?? 'No notices yet.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                              ),
                            ],
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 10),
                            itemBuilder: (context, index) {
                              final item = filtered[index];
                              return InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () => _openDetail(item),
                                child: Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: Theme.of(context).colorScheme.surface,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: item.isRead
                                          ? Theme.of(context).colorScheme.outlineVariant
                                          : AppColors.primary.withValues(alpha: 0.45),
                                    ),
                                  ),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      _categoryBadge(item.category),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    item.title,
                                                    style: TextStyle(
                                                      fontSize: 15,
                                                      fontWeight: item.isRead ? FontWeight.w500 : FontWeight.bold,
                                                    ),
                                                  ),
                                                ),
                                                if (!item.isRead)
                                                  Container(
                                                    width: 9,
                                                    height: 9,
                                                    decoration: const BoxDecoration(
                                                      color: AppColors.primary,
                                                      shape: BoxShape.circle,
                                                    ),
                                                  ),
                                              ],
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
                                            const SizedBox(height: 6),
                                            Text(
                                              _formatDate(item.publishedAt),
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: Theme.of(context).colorScheme.outline,
                                              ),
                                            ),
                                          ],
                                        ),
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
    );
  }
}
