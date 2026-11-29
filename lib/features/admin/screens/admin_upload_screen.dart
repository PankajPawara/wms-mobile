import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

import '../../../core/constants/app_colors.dart';
import '../../../core/database/app_database.dart';
import '../../settings/repositories/inventory_repository.dart';

class AdminUploadScreen extends ConsumerStatefulWidget {
  const AdminUploadScreen({super.key});

  @override
  ConsumerState<AdminUploadScreen> createState() => _AdminUploadScreenState();
}

class _AdminUploadScreenState extends ConsumerState<AdminUploadScreen> {
  static const _fileChannel = MethodChannel('com.example.wms_mobile/file_picker');

  String? _selectedFilePath;
  String? _selectedFileName;
  String _mode = 'smart';

  bool _isValidating = false;
  bool _isConfirming = false;
  double _progress = 0;

  Map<String, dynamic>? _validationSummary;
  Map<String, dynamic>? _commitResult;
  String? _error;

  Future<void> _pickFile() async {
    setState(() {
      _error = null;
      _commitResult = null;
    });
    try {
      final path = await _fileChannel.invokeMethod<String>('pickExcelFile');
      if (path == null || path.isEmpty) return;
      setState(() {
        _selectedFilePath = path;
        _selectedFileName = p.basename(path);
        _validationSummary = null;
      });
    } catch (e) {
      setState(() => _error = 'Failed to open file picker: $e');
    }
  }

  Future<void> _validateFile() async {
    final filePath = _selectedFilePath;
    if (filePath == null) return;
    setState(() {
      _isValidating = true;
      _error = null;
      _progress = 0.05;
      _validationSummary = null;
      _commitResult = null;
    });
    try {
      final repo = ref.read(inventoryRepositoryProvider);
      final data = await repo.validateExcelUpload(
        filePath,
        onProgress: (pVal) {
          if (mounted) setState(() => _progress = pVal);
        },
      );
      if (!mounted) return;
      setState(() {
        _validationSummary = data;
        _isValidating = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isValidating = false;
        _error = 'File validation failed: $e';
      });
    }
  }

  Future<void> _confirmUpload() async {
    final importId = _validationSummary?['import_id']?.toString();
    if (importId == null || importId.isEmpty) return;

    setState(() {
      _isConfirming = true;
      _error = null;
    });

    try {
      final repo = ref.read(inventoryRepositoryProvider);
      final res = await repo.confirmExcelUpload(importId: importId, mode: _mode);
      await repo.syncInventory(force: true, skipCheck: true);
      if (!mounted) return;
      setState(() {
        _isConfirming = false;
        _commitResult = res;
        _validationSummary = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Excel file uploaded & local catalog updated!'),
          backgroundColor: AppColors.success,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isConfirming = false;
        _error = 'Confirm & upload failed: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(appDatabaseProvider);
    final colorScheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
      children: [
        StreamBuilder<InventoryMeta?>(
          stream: db.select(db.inventoryMetas).watchSingleOrNull(),
          builder: (context, snapshot) {
            final meta = snapshot.data;
            String updatedStr = 'Never';
            if (meta != null && meta.lastUpdated.isNotEmpty) {
              try {
                updatedStr = DateFormat('dd MMM yyyy, hh:mm a')
                    .format(DateTime.parse(meta.lastUpdated).toLocal());
              } catch (_) {}
            }
            return Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colorScheme.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colorScheme.outlineVariant),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.success.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.table_view_rounded, color: AppColors.success),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          meta?.originalFilename.isNotEmpty == true
                              ? meta!.originalFilename
                              : 'Catalog ${meta?.currentVersion ?? 'v0'}',
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Version ${meta?.currentVersion ?? 'v0'} • Updated $updatedStr',
                          style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 16),

        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colorScheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.upload_file_rounded, color: AppColors.primary, size: 32),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Upload Inventory Excel File',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                'Select an .xlsx or .xls file. Validation previews added, changed, and skipped rows before updating the catalog.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: (_isValidating || _isConfirming) ? null : _pickFile,
                icon: const Icon(Icons.folder_open_rounded),
                label: Text(_selectedFileName == null ? 'Choose Excel File' : 'Change File'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              if (_selectedFileName != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.description_rounded, color: AppColors.success, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _selectedFileName!,
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () => setState(() {
                          _selectedFilePath = null;
                          _selectedFileName = null;
                          _validationSummary = null;
                        }),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                const Text('Update Mode', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                const SizedBox(height: 6),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'smart',
                      label: Text('Smart Update'),
                      icon: Icon(Icons.bolt_rounded),
                    ),
                    ButtonSegment(
                      value: 'full_replace',
                      label: Text('Full Replace'),
                      icon: Icon(Icons.swap_horiz_rounded),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (val) => setState(() => _mode = val.first),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: (_isValidating || _isConfirming) ? null : _validateFile,
                  icon: const Icon(Icons.fact_check_outlined),
                  label: Text(_isValidating ? 'Validating File...' : 'Validate File'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primaryDark,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ],
              if (_isValidating) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(value: _progress > 0 ? _progress : null),
              ],
            ],
          ),
        ),

        if (_error != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.adaptiveTint(context, AppColors.dangerLight, AppColors.danger),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.danger.withValues(alpha: 0.4)),
            ),
            child: Text(
              _error!,
              style: const TextStyle(color: AppColors.danger, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],

        if (_validationSummary != null) ...[
          const SizedBox(height: 16),
          _ValidationPreviewCard(
            validation: _validationSummary!,
            isConfirming: _isConfirming,
            onConfirm: _confirmUpload,
          ),
        ],

        if (_commitResult != null) ...[
          const SizedBox(height: 16),
          _UploadResultCard(result: _commitResult!),
        ],
      ],
    );
  }
}

class _ValidationPreviewCard extends StatelessWidget {
  final Map<String, dynamic> validation;
  final bool isConfirming;
  final VoidCallback onConfirm;

  const _ValidationPreviewCard({
    required this.validation,
    required this.isConfirming,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final summary = (validation['summary'] as Map?)?.cast<String, dynamic>() ??
        (validation['diff'] as Map?)?.cast<String, dynamic>() ??
        const {};
    final total = summary['total_rows'] ?? validation['total_rows'] ?? 0;
    final added = summary['added'] ?? 0;
    final changed = summary['changed'] ?? 0;
    final unchanged = summary['unchanged'] ?? 0;
    final removed = summary['removed'] ?? 0;
    final invalid = summary['invalid_rows'] ?? validation['invalid_rows'] ?? 0;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.adaptiveTint(
          context,
          AppColors.primaryLight.withValues(alpha: 0.45),
          AppColors.primary,
          darkAlpha: 0.18,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.adaptivePrimary(context).withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Validation Preview',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: AppColors.adaptivePrimary(context),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _StatPill('Total Rows', '$total', AppColors.primary),
              _StatPill('New', '+$added', AppColors.success),
              _StatPill('Changed', '$changed', AppColors.warning),
              _StatPill('Unchanged', '$unchanged', Colors.blueGrey),
              if ((removed as num) > 0) _StatPill('Not in File', '$removed', Colors.deepOrange),
              if ((invalid as num) > 0) _StatPill('Skipped/Invalid', '$invalid', AppColors.danger),
            ],
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: isConfirming ? null : onConfirm,
            icon: isConfirming
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.cloud_done_rounded),
            label: Text(isConfirming ? 'Applying Update...' : 'Confirm & Upload File'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.success,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );
  }
}

class _UploadResultCard extends StatelessWidget {
  final Map<String, dynamic> result;

  const _UploadResultCard({required this.result});

  @override
  Widget build(BuildContext context) {
    final versionObj = result['version'] is Map ? (result['version'] as Map).cast<String, dynamic>() : const <String, dynamic>{};
    final versionLabel = versionObj['version'] ?? result['version_number'] ?? result['version'] ?? '-';
    final total = versionObj['total_products'] ?? result['total_records'] ?? result['total'] ?? 0;
    final filename = result['original_filename'] ?? versionObj['original_filename'] ?? 'Excel File';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.adaptiveTint(context, AppColors.successLight, AppColors.success),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.success.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.check_circle_rounded, color: AppColors.success),
              SizedBox(width: 8),
              Text(
                'Inventory Upload Complete',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.success),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text('File: $filename', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          Text('Active Version: $versionLabel • Total Active Parts: $total', style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _StatPill(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        '$label: $value',
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
      ),
    );
  }
}
