import 'dart:async';

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimensions.dart';
import '../../../core/database/app_database.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers/page_cache_provider.dart';
import '../../../core/services/parts_master_service.dart';
import '../../../features/auth/providers/auth_provider.dart';
import '../../../shared/widgets/advanced_search_bar.dart';
import '../../settings/repositories/inventory_repository.dart';

/// Parts Master browser screen.
///
/// All authenticated users can VIEW. Admin / Acting Admin / Developer / Stock Manager can EDIT.
class PartsMasterScreen extends ConsumerStatefulWidget {
  const PartsMasterScreen({super.key});

  @override
  ConsumerState<PartsMasterScreen> createState() => _PartsMasterScreenState();
}

class _PartsMasterScreenState extends ConsumerState<PartsMasterScreen> {
  late final PartsMasterService _service;
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _debounce;

  String _searchByField = 'All Fields';
  String _sortField = 'Part No';
  String _sortOrder = 'Ascending';

  List<PartsMasterData> _items = [];
  int _page = 1;
  static const int _pageSize = 50;
  int _total = 0;
  int _totalPages = 1;
  bool _isLoading = true;
  bool _isOfflineFallback = false;

  @override
  void initState() {
    super.initState();
    final db = ref.read(appDatabaseProvider);
    _service = PartsMasterService(db);
    final cached = ref.read(partsMasterCacheProvider);
    if (cached != null &&
        cached.matches(
          page: _page,
          query: _searchCtrl.text.trim(),
          searchField: _searchByField,
          sortField: _sortField,
          sortOrder: _sortOrder,
        )) {
      _items = cached.items;
      _total = cached.total;
      _totalPages = cached.totalPages;
      _isOfflineFallback = cached.isOfflineFallback;
      _isLoading = false;
      if (DateTime.now().difference(cached.syncedAt) >= const Duration(minutes: 3)) {
        _loadPage(silent: true);
      }
    } else {
      _loadPage(resetPage: true);
    }
    _searchCtrl.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.removeListener(_onSearchChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      _loadPage(resetPage: true);
    });
  }

  String _mapSearchField() {
    return switch (_searchByField) {
      'Location' => 'location',
      'Description' => 'description',
      'Part No' => 'partNo',
      _ => 'all',
    };
  }

  String _mapSortField() {
    return switch (_sortField) {
      'Location' => 'location',
      _ => 'partNo',
    };
  }

  Future<void> _loadPage({bool resetPage = false, bool silent = false}) async {
    if (resetPage) _page = 1;
    final query = _searchCtrl.text.trim();

    if (!silent) {
      // Populate immediately from local SQLite before hitting network so tab switches feel instant.
      if (_items.isEmpty) {
        await _loadLocalFallback(query, markOfflineBadge: false);
      }
      if (mounted && _items.isEmpty) {
        setState(() {
          _isLoading = true;
        });
      }
    }

    final api = ref.read(apiClientProvider);
    final db = ref.read(appDatabaseProvider);

    try {
      final res = await api.get(
        ApiEndpoints.syncPartsMaster,
        queryParams: {
          'page': _page,
          'limit': _pageSize,
          if (query.isNotEmpty) 'search': query,
          'searchBy': _mapSearchField(),
          'sortBy': _mapSortField(),
          'sortOrder': _sortOrder == 'Descending' ? 'desc' : 'asc',
        },
      );

      final data = res['data'] as Map<String, dynamic>? ?? res;
      final rawItems = (data['items'] as List<dynamic>? ?? []);
      final total = (data['total'] as num?)?.toInt() ?? rawItems.length;
      final totalPages = (data['totalPages'] as num?)?.toInt() ??
          (total > 0 ? ((total - 1) ~/ _pageSize) + 1 : 1);

      final parsed = rawItems.whereType<Map>().map((raw) {
        final m = Map<String, dynamic>.from(raw);
        final loc = InventoryRepository.normalizeLocation(m['location']);
        return PartsMasterData(
          partNo: (m['partNo'] ?? m['part_no'] ?? '').toString().toUpperCase(),
          barcode: m['barcode']?.toString(),
          description: m['description']?.toString(),
          location: loc,
          mrp: (m['mrp'] as num?)?.toDouble() ?? 0.0,
          packQty: (m['packQty'] as num?)?.toInt() ?? 1,
          stockQty: (m['stockQty'] as num?)?.toInt() ?? 0,
          mfgMonth: m['mfgMonth']?.toString(),
          mfgYear: m['mfgYear']?.toString(),
          source: (m['source'] ?? 'catalog').toString(),
          lastSeenAt: (m['lastSeenAt'] ?? m['updatedAt'] ?? DateTime.now().toIso8601String()).toString(),
          createdAt: (m['createdAt'] ?? DateTime.now().toIso8601String()).toString(),
        );
      }).toList();

      // Cache current page in Drift in background
      if (parsed.isNotEmpty) {
        unawaited(
          db.batch((batch) {
            for (final item in parsed) {
              batch.insert(
                db.partsMaster,
                PartsMasterCompanion.insert(
                  partNo: item.partNo,
                  barcode: Value(item.barcode),
                  description: Value(item.description),
                  location: Value(item.location),
                  mrp: Value(item.mrp),
                  packQty: Value(item.packQty),
                  stockQty: Value(item.stockQty),
                  mfgMonth: Value(item.mfgMonth),
                  mfgYear: Value(item.mfgYear),
                  source: Value(item.source),
                  lastSeenAt: item.lastSeenAt,
                  createdAt: item.createdAt,
                ),
                mode: InsertMode.insertOrReplace,
              );
            }
          }).catchError((_) {}),
        );
      }

      ref.read(partsMasterCacheProvider.notifier).state = PartsMasterPageCache(
        items: parsed,
        page: _page,
        total: total,
        totalPages: totalPages,
        query: query,
        searchField: _searchByField,
        sortField: _sortField,
        sortOrder: _sortOrder,
        isOfflineFallback: false,
        syncedAt: DateTime.now(),
      );

      if (!mounted) return;
      setState(() {
        _items = parsed;
        _total = total;
        _totalPages = totalPages;
        _isOfflineFallback = false;
        _isLoading = false;
      });
    } catch (_) {
      // Offline / fallback: read local Drift PartsMaster or Inventory catalog
      await _loadLocalFallback(query);
    }
  }

  Future<void> _loadLocalFallback(String query, {bool markOfflineBadge = true}) async {
    final db = ref.read(appDatabaseProvider);
    final qLower = query.toLowerCase();

    var localPm = await _service.getAll();
    if (localPm.isEmpty) {
      // Fall back to downloaded catalog inventory if PartsMaster cache hasn't been populated yet
      final invItems = query.isEmpty
          ? await (db.select(db.inventory)..limit(200)).get()
          : await ref.read(inventoryRepositoryProvider).searchLocalInventory(
                query,
                field: _mapSearchField() == 'partNo' ? 'part_no' : _mapSearchField(),
                limit: 200,
              );
      localPm = invItems
          .map(
            (i) => PartsMasterData(
              partNo: i.partNo,
              barcode: i.barcode,
              description: i.description,
              location: InventoryRepository.normalizeLocation(i.location),
              mrp: i.price,
              packQty: 1,
              stockQty: i.stock,
              mfgMonth: null,
              mfgYear: null,
              source: 'catalog',
              lastSeenAt: DateTime.now().toIso8601String(),
              createdAt: DateTime.now().toIso8601String(),
            ),
          )
          .toList();
    } else if (qLower.isNotEmpty) {
      localPm = localPm.where((p) {
        if (_searchByField == 'Location') {
          return p.location?.toLowerCase().contains(qLower) ?? false;
        } else if (_searchByField == 'Description') {
          return p.description?.toLowerCase().contains(qLower) ?? false;
        } else if (_searchByField == 'Part No') {
          return p.partNo.toLowerCase().contains(qLower);
        }
        return p.partNo.toLowerCase().contains(qLower) ||
            (p.description?.toLowerCase().contains(qLower) ?? false) ||
            (p.location?.toLowerCase().contains(qLower) ?? false);
      }).toList();
    }

    if (_sortField == 'Location') {
      localPm.sort((a, b) {
        final locA = a.location?.toLowerCase() ?? '';
        final locB = b.location?.toLowerCase() ?? '';
        return _sortOrder == 'Descending' ? locB.compareTo(locA) : locA.compareTo(locB);
      });
    } else {
      localPm.sort((a, b) {
        final pA = a.partNo.toLowerCase();
        final pB = b.partNo.toLowerCase();
        return _sortOrder == 'Descending' ? pB.compareTo(pA) : pA.compareTo(pB);
      });
    }

    if (!mounted) return;
    setState(() {
      _items = localPm;
      _total = localPm.length;
      _totalPages = 1;
      _page = 1;
      _isOfflineFallback = markOfflineBadge;
      _isLoading = false;
    });
  }

  void _showEditSheet(PartsMasterData part) {
    final descCtrl = TextEditingController(text: part.description ?? '');
    final locCtrl = TextEditingController(text: part.location ?? '');
    final mrpCtrl = TextEditingController(
      text: part.mrp > 0 ? part.mrp.toStringAsFixed(2) : '',
    );
    bool saving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Theme.of(ctx).colorScheme.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Edit — ${part.partNo}',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const SizedBox(height: 16),
              _editField(descCtrl, 'Description', Icons.label_outline),
              const SizedBox(height: 12),
              _editField(locCtrl, 'Location', Icons.location_on_outlined),
              const SizedBox(height: 12),
              _editField(
                mrpCtrl,
                'MRP (₹)',
                Icons.currency_rupee,
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: saving
                      ? null
                      : () async {
                          setSheet(() => saving = true);
                          final normalizedLoc = InventoryRepository.normalizeLocation(locCtrl.text);
                          final cleanDesc = descCtrl.text.trim();
                          final parsedMrp = double.tryParse(mrpCtrl.text.trim());

                          await _service.manualUpdate(
                            partNo: part.partNo,
                            description: cleanDesc.isNotEmpty ? cleanDesc : null,
                            location: normalizedLoc,
                            mrp: parsedMrp,
                          );

                          try {
                            await ref.read(apiClientProvider).patch(
                              ApiEndpoints.syncPartsMasterItem(part.partNo),
                              data: {
                                if (cleanDesc.isNotEmpty) 'description': cleanDesc,
                                'location': normalizedLoc,
                                if (parsedMrp != null) 'mrp': parsedMrp,
                              },
                            );
                          } catch (_) {
                            // Local DB already updated; stays resilient offline
                          }

                          if (ctx.mounted) Navigator.pop(ctx);
                          await _loadPage();
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Save Changes'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _editField(
    TextEditingController ctrl,
    String label,
    IconData icon, {
    TextInputType keyboardType = TextInputType.text,
  }) {
    return TextField(
      controller: ctrl,
      keyboardType: keyboardType,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, size: 20, color: AppColors.primary),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authNotifierProvider);
    final canEdit = authState.user?.canManagePartsMaster ?? false;
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        AdvancedSearchBar(
          controller: _searchCtrl,
          onGoPressed: () {
            FocusScope.of(context).unfocus();
            _loadPage(resetPage: true);
          },
          onChanged: (_) {},
          onClear: () {
            _searchCtrl.clear();
            _loadPage(resetPage: true);
          },
          onScanPressed: () async {
            FocusScope.of(context).unfocus();
            final result = await context.push<String>('/scan-to-find', extra: {'returnResult': true});
            if (result != null && result.isNotEmpty) {
              _searchCtrl.text = result;
              _loadPage(resetPage: true);
            }
          },
          searchField: _searchByField,
          onSearchFieldChanged: (val) {
            if (val != null) {
              setState(() => _searchByField = val);
              _loadPage(resetPage: true);
            }
          },
          sortField: _sortField,
          onSortFieldChanged: (val) {
            if (val != null) {
              setState(() => _sortField = val);
              _loadPage(resetPage: true);
            }
          },
          sortOrder: _sortOrder,
          onSortOrderChanged: (val) {
            if (val != null) {
              setState(() => _sortOrder = val);
              _loadPage(resetPage: true);
            }
          },
        ),
        const Divider(height: 1, thickness: 1),

        if (!_isLoading)
          Container(
            color: colorScheme.surface,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Row(
              children: [
                Text(
                  _isOfflineFallback
                      ? '${_items.length} local parts shown'
                      : 'Showing ${_items.length} of $_total parts',
                  style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 12),
                ),
                const Spacer(),
                if (canEdit)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      'Edit enabled',
                      style: TextStyle(
                        color: AppColors.primary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),

        Expanded(
          child: _isLoading
              ? const Center(child: CircularProgressIndicator())
              : _items.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.inventory_2_outlined, size: 64, color: colorScheme.outline),
                          const SizedBox(height: 12),
                          Text(
                            _searchCtrl.text.trim().isEmpty
                                ? 'No parts available yet.\nDownload the latest inventory file or check connection.'
                                : 'No results for "${_searchCtrl.text.trim()}"',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: () => _loadPage(),
                      child: ListView.separated(
                        padding: const EdgeInsets.all(AppDimensions.md),
                        itemCount: _items.length + (_totalPages > 1 ? 1 : 0),
                        separatorBuilder: (_, __) => const SizedBox(height: AppDimensions.sm),
                        itemBuilder: (_, i) {
                          if (i == _items.length) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  OutlinedButton(
                                    onPressed: _page > 1
                                        ? () {
                                            setState(() => _page--);
                                            _loadPage();
                                          }
                                        : null,
                                    child: const Text('Previous'),
                                  ),
                                  Text(
                                    'Page $_page of $_totalPages',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                  ),
                                  OutlinedButton(
                                    onPressed: _page < _totalPages
                                        ? () {
                                            setState(() => _page++);
                                            _loadPage();
                                          }
                                        : null,
                                    child: const Text('Next'),
                                  ),
                                ],
                              ),
                            );
                          }
                          return _PartCard(
                            part: _items[i],
                            canEdit: canEdit,
                            onEdit: () => _showEditSheet(_items[i]),
                          );
                        },
                      ),
                    ),
        ),
      ],
    );
  }
}

class _PartCard extends StatelessWidget {
  final PartsMasterData part;
  final bool canEdit;
  final VoidCallback onEdit;

  const _PartCard({
    required this.part,
    required this.canEdit,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final loc = (part.location?.isNotEmpty == true)
        ? InventoryRepository.normalizeLocation(part.location)
        : 'NN';

    return Container(
      padding: const EdgeInsets.all(AppDimensions.md),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  part.partNo.toUpperCase(),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: AppColors.primary,
                  ),
                ),
              ),
              _SourceBadge(source: part.source),
              if (canEdit) ...[
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: onEdit,
                  child: Icon(Icons.edit_outlined, size: 18, color: colorScheme.onSurfaceVariant),
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),
          Text(
            (part.description?.isNotEmpty == true) ? part.description! : '—',
            style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 13),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              _chip(context, Icons.location_on_outlined, loc),
              _chip(
                context,
                Icons.currency_rupee,
                part.mrp > 0 ? part.mrp.toStringAsFixed(2) : '—',
              ),
              _chip(context, Icons.inventory_2_outlined, 'Stock: ${part.stockQty}'),
              if (part.mfgMonth?.isNotEmpty == true && part.mfgYear?.isNotEmpty == true)
                _chip(context, Icons.calendar_month_outlined, '${part.mfgMonth} ${part.mfgYear}'),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Last updated: ${_formatDate(part.lastSeenAt)}',
            style: TextStyle(color: colorScheme.outline, fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _chip(BuildContext context, IconData icon, String label) {
    final c = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: c),
        const SizedBox(width: 3),
        Text(label, style: TextStyle(fontSize: 12, color: c)),
      ],
    );
  }

  String _formatDate(String iso) {
    try {
      final d = DateTime.parse(iso).toLocal();
      return DateFormat('dd/MM/yyyy hh:mm a').format(d);
    } catch (_) {
      return iso;
    }
  }
}

class _SourceBadge extends StatelessWidget {
  final String source;
  const _SourceBadge({required this.source});

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (source) {
      'red_label' => ('Red Label', AppColors.info),
      'manual' => ('Manual', AppColors.warning),
      'catalog' => ('Catalog', AppColors.primary),
      _ => ('Synced', AppColors.success),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 10, color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}
