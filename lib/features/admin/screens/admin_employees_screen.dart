import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers/page_cache_provider.dart';

class AdminEmployeesScreen extends ConsumerStatefulWidget {
  const AdminEmployeesScreen({super.key});

  @override
  ConsumerState<AdminEmployeesScreen> createState() => _AdminEmployeesScreenState();
}

class _AdminEmployeesScreenState extends ConsumerState<AdminEmployeesScreen> {
  final _searchCtrl = TextEditingController();
  bool _loading = true;
  String? _error;
  String _roleFilter = 'all';
  List<Map<String, dynamic>> _users = [];
  Set<String> _onlineIds = {};

  static const _roles = [
    'picker',
    'checker',
    'stock_manager',
    'acting_admin',
    'admin',
    'developer',
  ];

  @override
  void initState() {
    super.initState();
    final cached = ref.read(adminEmployeesCacheProvider);
    if (cached != null) {
      _users = cached.users;
      _onlineIds = cached.onlineIds;
      _loading = false;
      if (DateTime.now().difference(cached.syncedAt) >= const Duration(seconds: 60)) {
        _loadUsers(silent: true);
      }
    } else {
      _loadUsers();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadUsers({bool silent = false}) async {
    if (!silent || _users.isEmpty) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final api = ref.read(apiClientProvider);
      final res = await api.get(ApiEndpoints.users, queryParams: {'limit': 200});
      final rawData = res['data'];
      final List<dynamic> list = rawData is List
          ? rawData
          : (rawData is Map
              ? (rawData['items'] as List? ?? rawData['users'] as List? ?? [])
              : (res['items'] as List? ?? res['users'] as List? ?? []));

      final parsedUsers = list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();

      final nextOnlineIds = <String>{};
      for (final u in parsedUsers) {
        if (u['is_online'] == true) {
          nextOnlineIds.add((u['_id'] ?? u['id'] ?? '').toString());
        }
      }
      try {
        final presenceRes = await api.get(ApiEndpoints.usersPresence);
        final presenceData = presenceRes['data'] as Map<String, dynamic>? ?? presenceRes;
        final onlineList = (presenceData['online_users'] as List? ?? []);
        for (final o in onlineList.whereType<Map>()) {
          final oid = (o['_id'] ?? o['id'] ?? '').toString();
          if (oid.isNotEmpty) nextOnlineIds.add(oid);
        }
      } catch (_) {}

      ref.read(adminEmployeesCacheProvider.notifier).state = AdminEmployeesCache(
        users: parsedUsers,
        onlineIds: nextOnlineIds,
        syncedAt: DateTime.now(),
      );

      if (!mounted) return;
      setState(() {
        _users = parsedUsers;
        _onlineIds = nextOnlineIds;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_users.isEmpty) _error = 'Could not load employees: $e';
      });
    }
  }

  List<Map<String, dynamic>> get _filtered {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _users.where((u) {
      final role = (u['role'] ?? '').toString();
      if (_roleFilter != 'all' && role != _roleFilter) return false;
      if (q.isEmpty) return true;
      final name = (u['name'] ?? '').toString().toLowerCase();
      final empId = (u['employee_id'] ?? '').toString().toLowerCase();
      return name.contains(q) || empId.contains(q) || role.contains(q);
    }).toList();
  }

  Future<void> _showCreateUserModal() async {
    final empCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final mobileCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    String selectedRole = 'picker';
    bool saving = false;
    String? formErr;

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
                const Text(
                  'Create Employee',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  'Default temporary password: Pass@1234 (forced change on first login)',
                  style: TextStyle(fontSize: 12, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: empCtrl,
                  decoration: const InputDecoration(labelText: 'Employee ID *', border: OutlineInputBorder()),
                  textCapitalization: TextCapitalization.characters,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Full Name *', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: selectedRole,
                  decoration: const InputDecoration(labelText: 'Role', border: OutlineInputBorder()),
                  items: _roles
                      .map((r) => DropdownMenuItem(value: r, child: Text(r.replaceAll('_', ' ').toUpperCase())))
                      .toList(),
                  onChanged: (v) => setModalState(() => selectedRole = v ?? 'picker'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: mobileCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Mobile (optional)', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email (optional)', border: OutlineInputBorder()),
                ),
                if (formErr != null) ...[
                  const SizedBox(height: 8),
                  Text(formErr!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          if (empCtrl.text.trim().isEmpty || nameCtrl.text.trim().isEmpty) {
                            setModalState(() => formErr = 'Employee ID and Name are required.');
                            return;
                          }
                          setModalState(() {
                            saving = true;
                            formErr = null;
                          });
                          try {
                            await ref.read(apiClientProvider).post(ApiEndpoints.users, data: {
                              'employee_id': empCtrl.text.trim().toUpperCase(),
                              'name': nameCtrl.text.trim(),
                              'role': selectedRole,
                              if (mobileCtrl.text.trim().isNotEmpty) 'mobile': mobileCtrl.text.trim(),
                              if (emailCtrl.text.trim().isNotEmpty) 'email': emailCtrl.text.trim(),
                            });
                            if (!ctx.mounted) return;
                            Navigator.pop(ctx);
                            _loadUsers();
                          } catch (e) {
                            setModalState(() {
                              saving = false;
                              formErr = 'Failed: $e';
                            });
                          }
                        },
                  style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                  child: Text(saving ? 'Creating...' : 'Create Employee'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showEmployeeDetails(Map<String, dynamic> user) async {
    final id = (user['_id'] ?? user['id'] ?? '').toString();
    final name = (user['name'] ?? '').toString();
    final empId = (user['employee_id'] ?? '').toString();
    final status = (user['status'] ?? 'active').toString();
    String selectedRole = (user['role'] ?? 'picker').toString();

    await showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              Text(
                '$empId • ${selectedRole.toUpperCase()} • ${status.toUpperCase()}',
                style: TextStyle(fontSize: 12, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: _roles.contains(selectedRole) ? selectedRole : 'picker',
                decoration: const InputDecoration(labelText: 'Change Role', border: OutlineInputBorder()),
                items: _roles
                    .map((r) => DropdownMenuItem(value: r, child: Text(r.replaceAll('_', ' ').toUpperCase())))
                    .toList(),
                onChanged: (v) async {
                  if (v == null || v == selectedRole) return;
                  await ref.read(apiClientProvider).put(ApiEndpoints.userById(id), data: {'role': v});
                  setModalState(() => selectedRole = v);
                  _loadUsers();
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.lock_reset_rounded),
                      label: const Text('Reset Pass@1234'),
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        await ref.read(apiClientProvider).post(ApiEndpoints.userResetPassword(id));
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        messenger.showSnackBar(
                          SnackBar(content: Text('Password reset to Pass@1234 for $empId')),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: Icon(status == 'active' ? Icons.block_rounded : Icons.check_circle_outline),
                      label: Text(status == 'active' ? 'Deactivate' : 'Activate'),
                      onPressed: () async {
                        final nextStatus = status == 'active' ? 'inactive' : 'active';
                        await ref
                            .read(apiClientProvider)
                            .patch(ApiEndpoints.userStatus(id), data: {'status': nextStatus});
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        _loadUsers();
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                icon: const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                label: const Text('Delete Employee', style: TextStyle(color: AppColors.danger)),
                onPressed: () async {
                  await ref.read(apiClientProvider).delete(ApiEndpoints.userById(id));
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  _loadUsers();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _filtered;

    return Stack(
      children: [
        Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Search by name or employee ID...',
                        prefixIcon: const Icon(Icons.search_rounded),
                        filled: true,
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    onPressed: _loadUsers,
                    tooltip: 'Refresh Employees',
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: ['all', 'picker', 'checker', 'stock_manager', 'admin']
                    .map(
                      (r) => Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(r == 'all' ? 'All' : r.replaceAll('_', ' ').toUpperCase()),
                          selected: _roleFilter == r,
                          onSelected: (_) => setState(() => _roleFilter = r),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
            const SizedBox(height: 8),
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
                                Text(
                                  _error!,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: AppColors.danger),
                                ),
                                const SizedBox(height: 12),
                                OutlinedButton.icon(
                                  onPressed: _loadUsers,
                                  icon: const Icon(Icons.refresh_rounded),
                                  label: const Text('Retry'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _loadUsers,
                          child: ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                            itemCount: items.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (context, idx) {
                              final u = items[idx];
                              final uid = (u['_id'] ?? u['id'] ?? '').toString();
                              final isOnline = _onlineIds.contains(uid) || u['is_online'] == true;
                              final isActive = (u['status'] ?? 'active') == 'active';
                              final nameStr = (u['name'] ?? 'U').toString();
                              final avatarChar = nameStr.isNotEmpty ? nameStr.substring(0, 1).toUpperCase() : 'U';

                              return ListTile(
                                onTap: () => _showEmployeeDetails(u),
                                tileColor: Theme.of(context).colorScheme.surface,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
                                ),
                                leading: Stack(
                                  children: [
                                    CircleAvatar(
                                      backgroundColor: AppColors.primary.withValues(alpha: 0.12),
                                      child: Text(
                                        avatarChar,
                                        style: TextStyle(
                                          color: AppColors.adaptivePrimary(context),
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      right: 0,
                                      bottom: 0,
                                      child: Container(
                                        width: 11,
                                        height: 11,
                                        decoration: BoxDecoration(
                                          color: isOnline
                                              ? AppColors.success
                                              : Theme.of(context).colorScheme.outline,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: Theme.of(context).colorScheme.surface,
                                            width: 1.5,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                title: Text(
                                  nameStr,
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                                subtitle: Text(
                                  'ID: ${u['employee_id'] ?? ''} • ${(u['role'] ?? '').toString().replaceAll('_', ' ').toUpperCase()}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                                trailing: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: isActive
                                        ? AppColors.adaptiveTint(context, AppColors.successLight, AppColors.success)
                                        : AppColors.adaptiveTint(context, AppColors.dangerLight, AppColors.danger),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    isActive ? (isOnline ? 'Online' : 'Active') : 'Inactive',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: isActive ? AppColors.success : AppColors.danger,
                                    ),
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
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            onPressed: _showCreateUserModal,
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: const Text('Add'),
          ),
        ),
      ],
    );
  }
}
