import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';

class AdminAnnouncementsScreen extends ConsumerStatefulWidget {
  const AdminAnnouncementsScreen({super.key});

  @override
  ConsumerState<AdminAnnouncementsScreen> createState() => _AdminAnnouncementsScreenState();
}

class _AdminAnnouncementsScreenState extends ConsumerState<AdminAnnouncementsScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    _loadAnnouncements();
  }

  Future<void> _loadAnnouncements() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ref.read(apiClientProvider).get(ApiEndpoints.announcementsAdminAll);
      final payload = res['data'];
      final rawList = payload is Map
          ? (payload['items'] as List? ?? payload['announcements'] as List? ?? [])
          : (payload as List? ?? res['items'] as List? ?? []);
      final list = rawList.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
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
        _error = isRouteMissing
            ? 'Announcements endpoint is not live on the remote server yet. Deploy wms-backend V2 to sync announcements.'
            : 'Failed to load announcements: $e';
      });
    }
  }

  Future<void> _showCreateDialog() async {
    final titleCtrl = TextEditingController();
    final msgCtrl = TextEditingController();
    String category = 'announcement';
    String priority = 'normal';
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
                const Text('Create Announcement', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Title *', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration: const InputDecoration(labelText: 'Type', border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: 'announcement', child: Text('Announcement')),
                    DropdownMenuItem(value: 'event', child: Text('Event')),
                    DropdownMenuItem(value: 'update', child: Text('App / File Update')),
                    DropdownMenuItem(value: 'location', child: Text('Location Update')),
                  ],
                  onChanged: (v) => setModalState(() => category = v ?? 'announcement'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: priority,
                  decoration: const InputDecoration(labelText: 'Priority', border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: 'normal', child: Text('Normal')),
                    DropdownMenuItem(value: 'important', child: Text('Important')),
                    DropdownMenuItem(value: 'urgent', child: Text('Urgent')),
                  ],
                  onChanged: (v) => setModalState(() => priority = v ?? 'normal'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: msgCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Message *', border: OutlineInputBorder()),
                ),
                SwitchListTile(
                  value: isPinned,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Pin Notice to Top'),
                  onChanged: (v) => setModalState(() => isPinned = v),
                ),
                SwitchListTile(
                  value: sendPush,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Send Push Notification on Publish'),
                  onChanged: (v) => setModalState(() => sendPush = v),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  icon: const Icon(Icons.send_rounded),
                  label: Text(saving ? 'Publishing...' : 'Publish Announcement'),
                  style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                  onPressed: saving
                      ? null
                      : () async {
                          if (titleCtrl.text.trim().isEmpty || msgCtrl.text.trim().isEmpty) return;
                          setModalState(() => saving = true);
                          try {
                            await ref.read(apiClientProvider).post(ApiEndpoints.announcements, data: {
                              'title': titleCtrl.text.trim(),
                              'body': msgCtrl.text.trim(),
                              'category': category,
                              'priority': priority,
                              'is_pinned': isPinned,
                              'publish_now': true,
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

  Future<void> _archive(String id) async {
    await ref.read(apiClientProvider).post(ApiEndpoints.announcementArchive(id));
    _loadAnnouncements();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        _loading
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
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 13),
                          ),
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
                              Center(child: Text('No announcements yet. Tap New Notice to create one.')),
                            ],
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                            itemCount: _items.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 10),
                            itemBuilder: (context, idx) {
                              final item = _items[idx];
                              final id = (item['_id'] ?? item['id'] ?? '').toString();
                              final title = (item['title'] ?? '').toString();
                              final body = (item['body'] ?? item['message'] ?? '').toString();
                              final cat = (item['category'] ?? 'announcement').toString();
                              final status = (item['status'] ?? 'published').toString();
                              final createdAt = (item['published_at'] ?? item['createdAt'] ?? '').toString();
                              String dateLabel = '';
                              try {
                                if (createdAt.isNotEmpty) {
                                  dateLabel = DateFormat('dd MMM, hh:mm a')
                                      .format(DateTime.parse(createdAt).toLocal());
                                }
                              } catch (_) {}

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
                                        Expanded(
                                          child: Text(
                                            title,
                                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                          ),
                                        ),
                                        Chip(
                                          label: Text(cat.toUpperCase(), style: const TextStyle(fontSize: 10)),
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
                                        Text(
                                          '${status.toUpperCase()} • $dateLabel',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                                          ),
                                        ),
                                        Row(
                                          children: [
                                            TextButton.icon(
                                              onPressed: () => _resendPush(id),
                                              icon: const Icon(Icons.notifications_active_outlined, size: 16),
                                              label: const Text('Push', style: TextStyle(fontSize: 12)),
                                            ),
                                            if (status != 'archived')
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
        Positioned(
          right: 16,
          bottom: 16,
          child: FloatingActionButton.extended(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            onPressed: _showCreateDialog,
            icon: const Icon(Icons.campaign_rounded),
            label: const Text('New Notice'),
          ),
        ),
      ],
    );
  }
}
