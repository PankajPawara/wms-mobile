import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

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

  String _formatDateTime(dynamic raw) {
    if (raw == null) return 'Never';
    final dt = DateTime.tryParse(raw.toString());
    if (dt == null) return 'Never';
    return DateFormat('dd MMM yyyy, hh:mm a').format(dt.toLocal());
  }

  String _roleLabel(String role) => role.replaceAll('_', ' ').toUpperCase();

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
    final addressCtrl = TextEditingController();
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
                  textCapitalization: TextCapitalization.words,
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: selectedRole,
                  decoration: const InputDecoration(labelText: 'Role', border: OutlineInputBorder()),
                  items: _roles
                      .map((r) => DropdownMenuItem(value: r, child: Text(_roleLabel(r))))
                      .toList(),
                  onChanged: (v) => setModalState(() => selectedRole = v ?? 'picker'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: mobileCtrl,
                  keyboardType: TextInputType.phone,
                  maxLength: 10,
                  decoration: const InputDecoration(
                    labelText: 'Mobile (10 digits) *',
                    counterText: '',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email *', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: addressCtrl,
                  maxLines: 2,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Address (optional)',
                    hintText: 'House / street / city...',
                    border: OutlineInputBorder(),
                  ),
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
                          final emp = empCtrl.text.trim().toUpperCase();
                          final name = nameCtrl.text.trim();
                          final mobile = mobileCtrl.text.trim();
                          final email = emailCtrl.text.trim();
                          final address = addressCtrl.text.trim();

                          if (emp.isEmpty || name.length < 2) {
                            setModalState(() => formErr = 'Employee ID and Full Name (min 2 chars) are required.');
                            return;
                          }
                          if (!RegExp(r'^[0-9]{10}$').hasMatch(mobile)) {
                            setModalState(() => formErr = 'Mobile must be a 10-digit number.');
                            return;
                          }
                          if (!email.contains('@') || !email.contains('.')) {
                            setModalState(() => formErr = 'Enter a valid email address.');
                            return;
                          }

                          setModalState(() {
                            saving = true;
                            formErr = null;
                          });
                          try {
                            await ref.read(apiClientProvider).post(ApiEndpoints.users, data: {
                              'employee_id': emp,
                              'name': name,
                              'role': selectedRole,
                              'mobile': mobile,
                              'email': email,
                              if (address.isNotEmpty) 'address': address,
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

  Future<void> _showEditEmployeeModal(Map<String, dynamic> user) async {
    final id = (user['_id'] ?? user['id'] ?? '').toString();
    final empCtrl = TextEditingController(text: (user['employee_id'] ?? '').toString());
    final nameCtrl = TextEditingController(text: (user['name'] ?? '').toString());
    final mobileCtrl = TextEditingController(text: (user['mobile'] ?? '').toString());
    final emailCtrl = TextEditingController(text: (user['email'] ?? '').toString());
    final addressCtrl = TextEditingController(text: (user['address'] ?? '').toString());
    final rawRole = (user['role'] ?? 'picker').toString();
    String selectedRole = _roles.contains(rawRole) ? rawRole : 'picker';
    String selectedStatus = (user['status'] ?? 'active').toString();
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
                  'Edit Employee Profile',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Full Name *', border: OutlineInputBorder()),
                  textCapitalization: TextCapitalization.words,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: empCtrl,
                  decoration: const InputDecoration(labelText: 'Employee ID *', border: OutlineInputBorder()),
                  textCapitalization: TextCapitalization.characters,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: mobileCtrl,
                  keyboardType: TextInputType.phone,
                  maxLength: 10,
                  decoration: const InputDecoration(
                    labelText: 'Mobile (10 digits) *',
                    counterText: '',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email *', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: addressCtrl,
                  maxLines: 2,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Address', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: selectedRole,
                        decoration: const InputDecoration(labelText: 'Role', border: OutlineInputBorder()),
                        items: _roles
                            .map((r) => DropdownMenuItem(value: r, child: Text(_roleLabel(r))))
                            .toList(),
                        onChanged: (v) => setModalState(() => selectedRole = v ?? 'picker'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: selectedStatus == 'inactive' ? 'inactive' : 'active',
                        decoration: const InputDecoration(labelText: 'Status', border: OutlineInputBorder()),
                        items: const [
                          DropdownMenuItem(value: 'active', child: Text('ACTIVE')),
                          DropdownMenuItem(value: 'inactive', child: Text('INACTIVE')),
                        ],
                        onChanged: (v) => setModalState(() => selectedStatus = v ?? 'active'),
                      ),
                    ),
                  ],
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
                          final emp = empCtrl.text.trim().toUpperCase();
                          final name = nameCtrl.text.trim();
                          final mobile = mobileCtrl.text.trim();
                          final email = emailCtrl.text.trim();
                          if (emp.isEmpty || name.length < 2) {
                            setModalState(() => formErr = 'Employee ID and Name are required.');
                            return;
                          }
                          if (!RegExp(r'^[0-9]{10}$').hasMatch(mobile)) {
                            setModalState(() => formErr = 'Mobile must be 10 digits.');
                            return;
                          }
                          if (!email.contains('@')) {
                            setModalState(() => formErr = 'Enter a valid email.');
                            return;
                          }
                          setModalState(() {
                            saving = true;
                            formErr = null;
                          });
                          try {
                            await ref.read(apiClientProvider).put(ApiEndpoints.userById(id), data: {
                              'employee_id': emp,
                              'name': name,
                              'mobile': mobile,
                              'email': email,
                              'address': addressCtrl.text.trim(),
                              'role': selectedRole,
                              'status': selectedStatus,
                            });
                            if (!ctx.mounted) return;
                            Navigator.pop(ctx);
                            _loadUsers();
                          } catch (e) {
                            setModalState(() {
                              saving = false;
                              formErr = 'Update failed: $e';
                            });
                          }
                        },
                  style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                  child: Text(saving ? 'Saving...' : 'Save Changes'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showEmployeeDetails(Map<String, dynamic> initialUser) async {
    var profile = Map<String, dynamic>.from(initialUser);
    final id = (profile['_id'] ?? profile['id'] ?? '').toString();
    bool fetchedLatest = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          if (!fetchedLatest && id.isNotEmpty) {
            fetchedLatest = true;
            ref.read(apiClientProvider).get(ApiEndpoints.userById(id)).then((res) {
              final fresh = res['data']?['user'] ?? res['data']?['item'] ?? res['data'];
              if (fresh is Map && ctx.mounted) {
                setModalState(() => profile = Map<String, dynamic>.from(fresh));
              }
            }).catchError((_) {});
          }

          final name = (profile['name'] ?? 'Employee').toString();
          final empId = (profile['employee_id'] ?? '').toString();
          final mobile = (profile['mobile'] ?? '').toString();
          final email = (profile['email'] ?? '').toString();
          final address = (profile['address'] ?? '').toString();
          final status = (profile['status'] ?? 'active').toString();
          final role = (profile['role'] ?? 'picker').toString();
          final isOnline = _onlineIds.contains(id) || profile['is_online'] == true;
          final isActive = status == 'active';
          final isFirstLogin = profile['is_first_login'] == true;
          final platform = (profile['last_device_platform'] ?? '').toString();
          final avatarChar = name.isNotEmpty ? name.substring(0, 1).toUpperCase() : 'U';
          final colorScheme = Theme.of(ctx).colorScheme;

          return DraggableScrollableSheet(
            initialChildSize: 0.78,
            minChildSize: 0.5,
            maxChildSize: 0.94,
            expand: false,
            builder: (_, scrollCtrl) => ListView(
              controller: scrollCtrl,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Stack(
                      children: [
                        CircleAvatar(
                          radius: 30,
                          backgroundColor: AppColors.primary.withValues(alpha: 0.14),
                          child: Text(
                            avatarChar,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: AppColors.adaptivePrimary(ctx),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 2,
                          bottom: 2,
                          child: Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              color: isOnline ? AppColors.success : colorScheme.outline,
                              shape: BoxShape.circle,
                              border: Border.all(color: colorScheme.surface, width: 2),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              _ProfileBadge(
                                label: empId,
                                bg: AppColors.primary.withValues(alpha: 0.12),
                                fg: AppColors.adaptivePrimary(ctx),
                              ),
                              _ProfileBadge(
                                label: _roleLabel(role),
                                bg: AppColors.cardBlue.withValues(alpha: 0.15),
                                fg: AppColors.cardBlueDark,
                              ),
                              _ProfileBadge(
                                label: isActive ? (isOnline ? 'Online' : 'Active') : 'Inactive',
                                bg: isActive
                                    ? AppColors.adaptiveTint(ctx, AppColors.successLight, AppColors.success)
                                    : AppColors.adaptiveTint(ctx, AppColors.dangerLight, AppColors.danger),
                                fg: isActive ? AppColors.success : AppColors.danger,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Edit Profile',
                      onPressed: () {
                        Navigator.pop(ctx);
                        _showEditEmployeeModal(profile);
                      },
                      icon: const Icon(Icons.edit_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Text(
                  'Contact & Personal Details',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  margin: EdgeInsets.zero,
                  child: Column(
                    children: [
                      _DetailRow(
                        icon: Icons.phone_rounded,
                        label: 'Mobile',
                        value: mobile.isNotEmpty ? mobile : 'Not provided',
                      ),
                      const Divider(height: 1),
                      _DetailRow(
                        icon: Icons.email_outlined,
                        label: 'Email',
                        value: email.isNotEmpty ? email : 'Not provided',
                      ),
                      const Divider(height: 1),
                      _DetailRow(
                        icon: Icons.location_on_outlined,
                        label: 'Address',
                        value: address.isNotEmpty ? address : 'Not provided',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Account & Activity Details',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  margin: EdgeInsets.zero,
                  child: Column(
                    children: [
                      _DetailRow(
                        icon: Icons.password_rounded,
                        label: 'Password Status',
                        value: isFirstLogin ? 'Temporary password (must change on login)' : 'Personal password set',
                      ),
                      const Divider(height: 1),
                      _DetailRow(
                        icon: Icons.wifi_tethering_rounded,
                        label: 'Last Seen',
                        value: _formatDateTime(profile['last_seen_at']),
                      ),
                      const Divider(height: 1),
                      _DetailRow(
                        icon: Icons.login_rounded,
                        label: 'Last Login',
                        value: _formatDateTime(profile['last_login_at']),
                      ),
                      if (platform.isNotEmpty) ...[
                        const Divider(height: 1),
                        _DetailRow(
                          icon: Icons.smartphone_rounded,
                          label: 'Device Platform',
                          value: platform,
                        ),
                      ],
                      const Divider(height: 1),
                      _DetailRow(
                        icon: Icons.calendar_today_rounded,
                        label: 'Member Since',
                        value: _formatDateTime(profile['createdAt']),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: _roles.contains(role) ? role : 'picker',
                  decoration: const InputDecoration(labelText: 'Change Role', border: OutlineInputBorder()),
                  items: _roles
                      .map((r) => DropdownMenuItem(value: r, child: Text(_roleLabel(r))))
                      .toList(),
                  onChanged: (v) async {
                    if (v == null || v == role) return;
                    await ref.read(apiClientProvider).put(ApiEndpoints.userById(id), data: {'role': v});
                    setModalState(() => profile['role'] = v);
                    _loadUsers();
                  },
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: const Text('Edit Details'),
                        style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _showEditEmployeeModal(profile);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.lock_reset_rounded, size: 18),
                        label: const Text('Reset Pass@1234'),
                        onPressed: () async {
                          final messenger = ScaffoldMessenger.of(context);
                          await ref.read(apiClientProvider).post(ApiEndpoints.userResetPassword(id));
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          messenger.showSnackBar(
                            SnackBar(content: Text('Password reset to Pass@1234 for $empId')),
                          );
                          _loadUsers();
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: Icon(isActive ? Icons.block_rounded : Icons.check_circle_outline, size: 18),
                        label: Text(isActive ? 'Deactivate' : 'Activate'),
                        onPressed: () async {
                          final nextStatus = isActive ? 'inactive' : 'active';
                          await ref
                              .read(apiClientProvider)
                              .patch(ApiEndpoints.userStatus(id), data: {'status': nextStatus});
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          _loadUsers();
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextButton.icon(
                        icon: const Icon(Icons.delete_outline_rounded, color: AppColors.danger, size: 18),
                        label: const Text('Delete', style: TextStyle(color: AppColors.danger)),
                        onPressed: () async {
                          final confirm = await showDialog<bool>(
                            context: ctx,
                            builder: (dCtx) => AlertDialog(
                              title: const Text('Delete Employee?'),
                              content: Text('Permanently remove $name ($empId)?'),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(dCtx, false), child: const Text('Cancel')),
                                FilledButton(
                                  style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                                  onPressed: () => Navigator.pop(dCtx, true),
                                  child: const Text('Delete'),
                                ),
                              ],
                            ),
                          );
                          if (confirm != true) return;
                          await ref.read(apiClientProvider).delete(ApiEndpoints.userById(id));
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          _loadUsers();
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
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
                children: ['all', ..._roles]
                    .map(
                      (r) => Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(r == 'all' ? 'All' : _roleLabel(r)),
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
                                  'ID: ${u['employee_id'] ?? ''} • ${_roleLabel((u['role'] ?? '').toString())}',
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

class _ProfileBadge extends StatelessWidget {
  final String label;
  final Color bg;
  final Color fg;

  const _ProfileBadge({
    required this.label,
    required this.bg,
    required this.fg,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppColors.adaptivePrimary(context)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 11.5, color: colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
