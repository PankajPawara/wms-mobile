import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers/page_cache_provider.dart';
import '../../../shared/utils/communication_styles.dart';

class AdminAnnouncementsScreen extends ConsumerStatefulWidget {
  const AdminAnnouncementsScreen({super.key});

  @override
  ConsumerState<AdminAnnouncementsScreen> createState() => _AdminAnnouncementsScreenState();
}

class _AdminAnnouncementsScreenState extends ConsumerState<AdminAnnouncementsScreen> {
  bool _loading = true;
  String? _error;
  String _statusFilter = '';
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _employees = [];

  @override
  void initState() {
    super.initState();
    final cached = ref.read(adminAnnouncementsCacheProvider);
    if (cached != null) {
      _items = cached.items;
      _loading = false;
      if (DateTime.now().difference(cached.syncedAt) >= const Duration(seconds: 60)) {
        _loadAnnouncements(silent: true);
      }
    } else {
      _loadAnnouncements();
    }
    _loadEmployees();
  }

  Future<void> _loadEmployees() async {
    try {
      final res = await ref.read(apiClientProvider).get(ApiEndpoints.users, queryParams: {'limit': 200});
      final payload = res['data'];
      final raw = payload is Map ? (payload['items'] as List? ?? payload['users'] as List? ?? []) : [];
      if (mounted) {
        setState(() {
          _employees = raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _loadAnnouncements({bool silent = false}) async {
    if (!silent || _items.isEmpty) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final res = await ref.read(apiClientProvider).get(
            ApiEndpoints.announcementsAdminAll,
            queryParams: {if (_statusFilter.isNotEmpty) 'status': _statusFilter},
          );
      final payload = res['data'];
      final rawList = payload is Map
          ? (payload['items'] as List? ?? payload['announcements'] as List? ?? [])
          : (payload as List? ?? res['items'] as List? ?? []);
      final list = rawList.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      if (_statusFilter.isEmpty) {
        ref.read(adminAnnouncementsCacheProvider.notifier).state = AdminAnnouncementsCache(
          items: list,
          syncedAt: DateTime.now(),
        );
      }
      ref.read(noticesCacheProvider.notifier).state = null;
      if (!mounted) return;
      setState(() {
        _items = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      final isRouteMissing = e.toString().contains('Route not found') || e.toString().contains('404');
      setState(() {
        _loading = false;
        if (_items.isEmpty) {
          _error = isRouteMissing
              ? 'Announcements endpoint is not live on the remote server yet. Deploy wms-backend V2 to sync.'
              : 'Failed to load communications: $e';
        }
      });
    }
  }

  Future<DateTime?> _pickLocalDateTime(BuildContext ctx, DateTime? initial) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: ctx,
      initialDate: initial ?? now.add(const Duration(minutes: 10)),
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 2),
    );
    if (date == null || !ctx.mounted) return null;
    final time = await showTimePicker(
      context: ctx,
      initialTime: TimeOfDay.fromDateTime(initial ?? now.add(const Duration(minutes: 15))),
    );
    if (time == null) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  Future<void> _showCreateDialog() async {
    final titleCtrl = TextEditingController();
    final msgCtrl = TextEditingController();
    String category = 'announcement';
    String priority = 'normal';
    String visibility = 'public';
    String? recipientId;
    String publishMode = 'now'; // 'now' | 'schedule' | 'draft'
    DateTime? publishAtLocal;
    bool isPinned = false;
    bool sendPush = true;
    bool saving = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('New Communication', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Title *', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: category,
                        decoration: const InputDecoration(labelText: 'Category', border: OutlineInputBorder()),
                        items: const [
                          DropdownMenuItem(value: 'announcement', child: Text('Announcement')),
                          DropdownMenuItem(value: 'notice', child: Text('Notice')),
                          DropdownMenuItem(value: 'update', child: Text('Update')),
                          DropdownMenuItem(value: 'event', child: Text('Event')),
                        ],
                        onChanged: (v) => setModalState(() => category = v ?? 'announcement'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: priority,
                        decoration: const InputDecoration(labelText: 'Priority', border: OutlineInputBorder()),
                        items: const [
                          DropdownMenuItem(value: 'low', child: Text('Low')),
                          DropdownMenuItem(value: 'normal', child: Text('Normal')),
                          DropdownMenuItem(value: 'high', child: Text('High')),
                          DropdownMenuItem(value: 'urgent', child: Text('Urgent')),
                        ],
                        onChanged: (v) => setModalState(() => priority = v ?? 'normal'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: visibility,
                  decoration: const InputDecoration(labelText: 'Audience', border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: 'public', child: Text('Public (All Employees)')),
                    DropdownMenuItem(value: 'personal', child: Text('Personal (Specific Employee)')),
                  ],
                  onChanged: (v) => setModalState(() => visibility = v ?? 'public'),
                ),
                if (visibility == 'personal') ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: recipientId,
                    decoration: const InputDecoration(labelText: 'Recipient Employee *', border: OutlineInputBorder()),
                    items: _employees
                        .map(
                          (u) => DropdownMenuItem(
                            value: (u['_id'] ?? u['id']).toString(),
                            child: Text('${u['name'] ?? ''} (${u['employee_id'] ?? ''})'),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setModalState(() => recipientId = v),
                  ),
                ],
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: publishMode,
                  decoration: const InputDecoration(labelText: 'Delivery Mode', border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: 'now', child: Text('Publish Now')),
                    DropdownMenuItem(value: 'schedule', child: Text('Schedule for Later')),
                    DropdownMenuItem(value: 'draft', child: Text('Save as Draft')),
                  ],
                  onChanged: (v) => setModalState(() => publishMode = v ?? 'now'),
                ),
                if (publishMode == 'schedule') ...[
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await _pickLocalDateTime(ctx, publishAtLocal);
                      if (picked != null) setModalState(() => publishAtLocal = picked);
                    },
                    icon: const Icon(Icons.schedule_rounded),
                    label: Text(
                      publishAtLocal != null
                          ? 'Scheduled: ${DateFormat('dd MMM yyyy, hh:mm a').format(publishAtLocal!)}'
                          : 'Pick Publish Date & Time *',
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: msgCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Message *', border: OutlineInputBorder()),
                ),
                SwitchListTile(
                  value: isPinned,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Pin to Top'),
                  onChanged: (v) => setModalState(() => isPinned = v),
                ),
                if (visibility == 'public')
                  SwitchListTile(
                    value: sendPush,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Send Push Notification on Publish'),
                    onChanged: (v) => setModalState(() => sendPush = v),
                  ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  icon: const Icon(Icons.send_rounded),
                  label: Text(
                    saving
                        ? 'Saving...'
                        : publishMode == 'schedule'
                            ? 'Schedule Communication'
                            : publishMode == 'draft'
                                ? 'Save Draft'
                                : 'Publish Now',
                  ),
                  style: FilledButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
                  onPressed: saving
                      ? null
                      : () async {
                          if (titleCtrl.text.trim().isEmpty || msgCtrl.text.trim().isEmpty) return;
                          if (visibility == 'personal' && (recipientId == null || recipientId!.isEmpty)) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Please select a recipient employee.')),
                            );
                            return;
                          }
                          if (publishMode == 'schedule') {
                            if (publishAtLocal == null || !publishAtLocal!.isAfter(DateTime.now())) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Scheduled time must be in the future.')),
                              );
                              return;
                            }
                          }
                          setModalState(() => saving = true);
                          try {
                            await ref.read(apiClientProvider).post(ApiEndpoints.announcements, data: {
                              'title': titleCtrl.text.trim(),
                              'body': msgCtrl.text.trim(),
                              'category': category,
                              'priority': priority,
                              'visibility': visibility,
                              if (visibility == 'personal') 'recipient_id': recipientId,
                              'is_pinned': isPinned,
                              'publish_mode': publishMode,
                              'publish_now': publishMode == 'now',
                              'schedule_for_later': publishMode == 'schedule',
                              if (publishMode == 'schedule' && publishAtLocal != null)
                                'publish_at': publishAtLocal!.toUtc().toIso8601String(),
                              'send_push': sendPush,
                            });
                            if (!ctx.mounted) return;
                            Navigator.pop(ctx);
                            _loadAnnouncements();
                          } catch (_) {
                            setModalState(() => saving = false);
                          }
                        },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _resendPush(String id) async {
    try {
      await ref.read(apiClientProvider).post(ApiEndpoints.announcementResendPush(id));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Push notification re-sent!')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Resend failed: $e'), backgroundColor: AppColors.danger),
      );
    }
  }

  Future<void> _cancelSchedule(String id) async {
    await ref.read(apiClientProvider).post(ApiEndpoints.announcementCancel(id));
    _loadAnnouncements();
  }

  Future<void> _archive(String id) async {
    await ref.read(apiClientProvider).post(ApiEndpoints.announcementArchive(id));
    _loadAnnouncements();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Stack(
        children: [
          Column(
            children: [
              SizedBox(
                height: 46,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  children: [
                    for (final st in const [
                      ('', 'All'),
                      ('published', 'Published'),
                      ('scheduled', 'Scheduled'),
                      ('draft', 'Drafts'),
                      ('cancelled', 'Cancelled'),
                      ('archived', 'Archived'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(st.$2, style: const TextStyle(fontSize: 12)),
                          selected: _statusFilter == st.$1,
                          onSelected: (_) {
                            setState(() => _statusFilter = st.$1);
                            _loadAnnouncements();
                          },
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.cloud_off_rounded, size: 42, color: AppColors.warning),
                                  const SizedBox(height: 10),
                                  Text(_error!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13)),
                                  const SizedBox(height: 12),
                                  OutlinedButton.icon(
                                    onPressed: _loadAnnouncements,
                                    icon: const Icon(Icons.refresh_rounded),
                                    label: const Text('Retry'),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: _loadAnnouncements,
                            child: _items.isEmpty
                                ? ListView(
                                    children: const [
                                      SizedBox(height: 120),
                                      Center(child: Text('No communications found.')),
                                    ],
                                  )
                                : ListView.separated(
                                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                                    itemCount: _items.length,
                                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                                    itemBuilder: (context, idx) {
                                      final item = _items[idx];
                                      final id = (item['_id'] ?? item['id'] ?? '').toString();
                                      final title = (item['title'] ?? '').toString();
                                      final body = (item['body'] ?? item['message'] ?? '').toString();
                                      final cat = (item['category'] ?? 'announcement').toString();
                                      final status = (item['status'] ?? 'published').toString();
                                      final timeIso =
                                          (item['publish_at'] ?? item['published_at'] ?? item['createdAt'] ?? '')
                                              .toString();
                                      String dateLabel = '';
                                      try {
                                        if (timeIso.isNotEmpty) {
                                          dateLabel = DateFormat('dd MMM, hh:mm a')
                                              .format(DateTime.parse(timeIso).toLocal());
                                        }
                                      } catch (_) {}
                                      final catStyle = CommunicationStyles.category(cat);

                                      return Container(
                                        padding: const EdgeInsets.all(14),
                                        decoration: BoxDecoration(
                                          color: Theme.of(context).colorScheme.surface,
                                          borderRadius: BorderRadius.circular(14),
                                          border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                                        ),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Icon(catStyle.icon, size: 16, color: catStyle.color),
                                                const SizedBox(width: 6),
                                                Expanded(
                                                  child: Text(
                                                    title,
                                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                                  ),
                                                ),
                                                Chip(
                                                  label: Text(catStyle.label, style: const TextStyle(fontSize: 10)),
                                                  visualDensity: VisualDensity.compact,
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            Text(body, style: const TextStyle(fontSize: 12)),
                                            const SizedBox(height: 8),
                                            Row(
                                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    '${status.toUpperCase()} • $dateLabel',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                                                    ),
                                                  ),
                                                ),
                                                Row(
                                                  children: [
                                                    if (status == 'scheduled')
                                                      TextButton(
                                                        onPressed: () => _cancelSchedule(id),
                                                        child: const Text('Cancel', style: TextStyle(fontSize: 12)),
                                                      ),
                                                    if (status == 'published')
                                                      TextButton.icon(
                                                        onPressed: () => _resendPush(id),
                                                        icon: const Icon(Icons.notifications_active_outlined, size: 16),
                                                        label: const Text('Push', style: TextStyle(fontSize: 12)),
                                                      ),
                                                    if (status != 'archived' && status != 'cancelled')
                                                      IconButton(
                                                        tooltip: 'Archive',
                                                        icon: const Icon(Icons.archive_outlined, size: 18),
                                                        onPressed: () => _archive(id),
                                                      ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ],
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
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              onPressed: _showCreateDialog,
              icon: const Icon(Icons.campaign_rounded),
              label: const Text('New Communication'),
            ),
          ),
        ],
      ),
    );
  }
}
