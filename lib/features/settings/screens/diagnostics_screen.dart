import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' hide Column, Table;
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimensions.dart';
import '../../../core/database/app_database.dart';
import '../../../shared/widgets/sync_progress_dialog.dart';
import '../../auth/providers/auth_provider.dart';
import '../repositories/inventory_repository.dart';

class DiagnosticsScreen extends ConsumerStatefulWidget {
  const DiagnosticsScreen({super.key});

  @override
  ConsumerState<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends ConsumerState<DiagnosticsScreen> {
  // Sync status states
  String _syncStatus = 'unknown';
  String _syncTime = '--';
  String _syncError = '';
  String _downloadedFilename = 'Not downloaded yet';
  String _versionLabel = 'v0';

  // Database counts states
  int _inventoryCount = 0;
  int _scanEventsCount = 0;
  int _syncQueueCount = 0;

  // Catalog viewer states
  List<InventoryData> _catalogItems = [];
  int _currentPage = 1;
  int _totalCatalogItems = 0;
  bool _isLoadingCatalog = false;

  // Catalog filter/sort states
  final _searchController = TextEditingController();
  String _searchTerm = '';
  String _searchBy = 'all';
  String _sortBy = 'location';
  String _sortOrder = 'asc';

  @override
  void initState() {
    super.initState();
    _loadSyncAndDiagnosticData();
    _loadLocalCatalog();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadSyncAndDiagnosticData() async {
    final db = ref.read(appDatabaseProvider);
    final repo = ref.read(inventoryRepositoryProvider);

    // Read AppSettings
    final settings = await db.select(db.appSettings).get();
    final status = settings.firstWhere((e) => e.key == 'last_sync_status', orElse: () => const AppSetting(key: 'last_sync_status', value: 'unknown')).value;
    final time = settings.firstWhere((e) => e.key == 'last_sync_time', orElse: () => const AppSetting(key: 'last_sync_time', value: '--')).value;
    final error = settings.firstWhere((e) => e.key == 'last_sync_error', orElse: () => const AppSetting(key: 'last_sync_error', value: '')).value;

    // Read DB Counts
    final counts = await repo.getDatabaseSummary();
    final meta = await repo.getLocalMeta();
    final scanCountExpr = db.scanEvents.id.count();
    final scanTotal = (await (db.selectOnly(db.scanEvents)..addColumns([scanCountExpr]))
            .map((r) => r.read(scanCountExpr))
            .getSingle()) ??
        0;

    if (mounted) {
      setState(() {
        _syncStatus = status;
        _syncTime = time;
        _syncError = error;
        _inventoryCount = counts['inventory'] ?? 0;
        _scanEventsCount = scanTotal;
        _syncQueueCount = counts['sync_queue'] ?? 0;
        _downloadedFilename = meta?.originalFilename.isNotEmpty == true
            ? meta!.originalFilename
            : 'Catalog ${meta?.currentVersion ?? 'v0'}';
        _versionLabel = meta?.currentVersion ?? 'v0';
      });
    }
  }

  Future<void> _loadLocalCatalog() async {
    setState(() => _isLoadingCatalog = true);
    final db = ref.read(appDatabaseProvider);

    try {
      Expression<bool> buildFilter(var t) {
        if (_searchTerm.isEmpty) return const Constant(true);
        final pattern = '%$_searchTerm%';
        if (_searchBy == 'part_no') return t.partNo.like(pattern);
        if (_searchBy == 'barcode') return t.barcode.like(pattern);
        if (_searchBy == 'description') return t.description.like(pattern);
        if (_searchBy == 'location') return t.location.like(pattern);
        return t.partNo.like(pattern) | t.barcode.like(pattern) | t.description.like(pattern);
      }

      // Count query
      final countQuery = db.selectOnly(db.inventory)
        ..where(buildFilter(db.inventory))
        ..addColumns([db.inventory.id.count()]);
      final total = (await countQuery.map((row) => row.read(db.inventory.id.count())).getSingle()) ?? 0;

      // Data query
      final dataQuery = db.select(db.inventory)
        ..where((t) => buildFilter(t));

      final sortMode = _sortOrder == 'desc' ? OrderingMode.desc : OrderingMode.asc;
      dataQuery.orderBy([
        (t) {
          if (_sortBy == 'location') return OrderingTerm(expression: t.location, mode: sortMode);
          if (_sortBy == 'barcode') return OrderingTerm(expression: t.barcode, mode: sortMode);
          return OrderingTerm(expression: t.partNo, mode: sortMode);
        }
      ]);

      dataQuery.limit(10, offset: (_currentPage - 1) * 10);
      final items = await dataQuery.get();

      if (mounted) {
        setState(() {
          _catalogItems = items;
          _totalCatalogItems = total;
          _isLoadingCatalog = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _catalogItems = [];
          _totalCatalogItems = 0;
          _isLoadingCatalog = false;
        });
      }
    }
  }

  Future<void> _handleForceSync() async {
    try {
      final repo = ref.read(inventoryRepositoryProvider);

      await SyncProgressDialog.show(
        context,
        (onProgress) => repo.syncInventory(force: true, skipCheck: false, onProgress: onProgress),
        title: 'Downloading Latest File',
        successMessage: 'File Downloaded!',
      );

      await _loadSyncAndDiagnosticData();
      await _loadLocalCatalog();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('File download check finished. Status updated!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Download failed: $e')),
        );
      }
    }
  }

  void _onSearchSubmit() {
    setState(() {
      _searchTerm = _searchController.text.trim();
      _currentPage = 1;
    });
    _loadLocalCatalog();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final statusColor = _syncStatus == 'success'
        ? AppColors.success
        : (_syncStatus == 'failed' ? AppColors.danger : colorScheme.onSurfaceVariant);
    final statusLabel = _syncStatus.toUpperCase();
    final primaryAccent = AppColors.adaptivePrimary(context);
    final cardDecoration = BoxDecoration(
      color: colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
      border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.6)),
    );

    return Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: ListView(
          padding: const EdgeInsets.all(AppDimensions.md),
          children: [
            // ── SECTION 1: SYNC LOG HEALTH ───────────────────────────────
            const _SectionHeader(title: 'SYNC HEALTH LOGS'),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: cardDecoration,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Last Sync Status:', style: TextStyle(fontWeight: FontWeight.w600)),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          statusLabel,
                          style: TextStyle(color: statusColor, fontWeight: FontWeight.bold, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Last Execution Time:', style: TextStyle(fontSize: 13, color: colorScheme.onSurfaceVariant)),
                      Text(
                        DateTime.tryParse(_syncTime) != null
                            ? DateFormat('dd/MM/yyyy hh:mm a').format(DateTime.parse(_syncTime).toLocal())
                            : _syncTime,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                  
                  // Render error message block if failed
                  if (_syncStatus == 'failed' && _syncError.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    const Text('Error Details:', style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600, fontSize: 13)),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(12),
                      constraints: const BoxConstraints(maxHeight: 140),
                      decoration: BoxDecoration(
                        color: AppColors.adaptiveTint(context, AppColors.dangerLight, AppColors.danger),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.danger.withValues(alpha: 0.25)),
                      ),
                      child: SingleChildScrollView(
                        child: Text(
                          _syncError,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                            color: AppColors.danger,
                          ),
                        ),
                      ),
                    ),
                  ],
                  
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Downloaded File:', style: TextStyle(fontSize: 13, color: colorScheme.onSurfaceVariant)),
                      Flexible(
                        child: Text(
                          '$_downloadedFilename ($_versionLabel)',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _handleForceSync,
                            icon: const Icon(Icons.download_rounded),
                            label: const Text('Download Latest File'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                        if (ref.watch(authNotifierProvider).user?.isAdminOrAbove ?? false) ...[
                          const SizedBox(width: 8),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: () => context.push('/admin/upload'),
                              icon: const Icon(Icons.upload_file_rounded),
                              label: const Text('Upload Excel File'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.warning,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),
                          ),
                        ]
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // ── SECTION 2: COUNTS SUMMARY ─────────────────────────────────
            const _SectionHeader(title: 'SQLITE STATS'),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: cardDecoration,
              child: Row(
                children: [
                  _CountBadge(label: 'Catalog', count: _inventoryCount, icon: Icons.inventory_2_rounded),
                  _CountBadge(label: 'Scan Events', count: _scanEventsCount, icon: Icons.qr_code_scanner_rounded),
                  _CountBadge(label: 'Sync Queue', count: _syncQueueCount, icon: Icons.cloud_upload_rounded),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // ── SECTION 3: CATALOG VIEWER ──────────────────────────────────
            const _SectionHeader(title: 'SQLITE INVENTORY VIEWER (10 PER PAGE)'),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: cardDecoration,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Search & Fields Selector
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          decoration: InputDecoration(
                            hintText: 'Search catalog...',
                            hintStyle: const TextStyle(fontSize: 13),
                            prefixIcon: const Icon(Icons.search_rounded, size: 18),
                            isDense: true,
                            contentPadding: const EdgeInsets.all(10),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(color: colorScheme.outlineVariant),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(color: colorScheme.outlineVariant),
                            ),
                          ),
                          onSubmitted: (_) => _onSearchSubmit(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: _onSearchSubmit,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          elevation: 0,
                        ),
                        child: const Text('Go', style: TextStyle(fontSize: 13)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  
                  // Dropdown filters
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        // Search By
                        _DropdownSelector<String>(
                          label: 'Search Field',
                          value: _searchBy,
                          items: const {
                            'all': 'All Fields',
                            'part_no': 'Part No',
                            'barcode': 'Barcode',
                            'description': 'Description',
                            'location': 'Location',
                          },
                          onChanged: (val) {
                            if (val != null) {
                              setState(() {
                                _searchBy = val;
                                _currentPage = 1;
                              });
                              _loadLocalCatalog();
                            }
                          },
                        ),
                        const SizedBox(width: 8),
                        
                        // Sort By
                        _DropdownSelector<String>(
                          label: 'Sort Field',
                          value: _sortBy,
                          items: const {
                            'part_no': 'Part No',
                            'location': 'Location',
                            'barcode': 'Barcode',
                          },
                          onChanged: (val) {
                            if (val != null) {
                              setState(() {
                                _sortBy = val;
                                _currentPage = 1;
                              });
                              _loadLocalCatalog();
                            }
                          },
                        ),
                        const SizedBox(width: 8),
                        
                        // Sort Order
                        _DropdownSelector<String>(
                          label: 'Order',
                          value: _sortOrder,
                          items: const {
                            'asc': 'Ascending',
                            'desc': 'Descending',
                          },
                          onChanged: (val) {
                            if (val != null) {
                              setState(() {
                                _sortOrder = val;
                                _currentPage = 1;
                              });
                              _loadLocalCatalog();
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 24),

                  // Catalog Items List
                  if (_isLoadingCatalog) ...[
                    const SizedBox(
                      height: 150,
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  ] else if (_catalogItems.isEmpty) ...[
                    SizedBox(
                      height: 150,
                      child: Center(
                        child: Text(
                          'No inventory parts found matching criteria.',
                          style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 13),
                        ),
                      ),
                    ),
                  ] else ...[
                    ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _catalogItems.length,
                      separatorBuilder: (_, __) => const Divider(height: 12),
                      itemBuilder: (context, index) {
                        final item = _catalogItems[index];
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    item.partNo,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                      color: colorScheme.onSurface,
                                    ),
                                  ),
                                  const Spacer(),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: AppColors.adaptiveTint(context, AppColors.primaryLight, AppColors.primary),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      item.location,
                                      style: TextStyle(
                                        color: primaryAccent,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              if (item.description != null && item.description!.isNotEmpty)
                                Text(
                                  item.description!,
                                  style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 12),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              Text(
                                'Barcode: ${item.barcode}',
                                style: TextStyle(color: colorScheme.onSurfaceVariant.withValues(alpha: 0.78), fontSize: 11),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    
                    // Pagination Buttons
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        ElevatedButton(
                          onPressed: _currentPage > 1
                              ? () {
                                  setState(() => _currentPage--);
                                  _loadLocalCatalog();
                                }
                              : null,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: colorScheme.surfaceContainerHighest,
                            foregroundColor: colorScheme.onSurface,
                            elevation: 0,
                            side: BorderSide(color: colorScheme.outlineVariant),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                          ),
                          child: const Text('Previous'),
                        ),
                        Text(
                          'Page $_currentPage of ${((_totalCatalogItems - 1) / 10).floor() + 1}',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: colorScheme.onSurfaceVariant),
                        ),
                        ElevatedButton(
                          onPressed: _currentPage * 10 < _totalCatalogItems
                              ? () {
                                  setState(() => _currentPage++);
                                  _loadLocalCatalog();
                                }
                              : null,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: colorScheme.surfaceContainerHighest,
                            foregroundColor: colorScheme.onSurface,
                            elevation: 0,
                            side: BorderSide(color: colorScheme.outlineVariant),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                          ),
                          child: const Text('Next'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  final String label;
  final int count;
  final IconData icon;

  const _CountBadge({
    required this.label,
    required this.count,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Column(
        children: [
          Icon(icon, color: AppColors.adaptivePrimary(context), size: 24),
          const SizedBox(height: 6),
          Text(
            count.toString(),
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: colorScheme.onSurface),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _DropdownSelector<T> extends StatelessWidget {
  final String label;
  final T value;
  final Map<T, String> items;
  final ValueChanged<T?> onChanged;

  const _DropdownSelector({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 10, color: colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          height: 34,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: colorScheme.outlineVariant),
            color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              value: value,
              dropdownColor: colorScheme.surfaceContainerHigh,
              style: TextStyle(fontSize: 12, color: colorScheme.onSurface, fontWeight: FontWeight.w500),
              items: items.entries.map((e) {
                return DropdownMenuItem<T>(
                  value: e.key,
                  child: Text(e.value),
                );
              }).toList(),
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }
}
