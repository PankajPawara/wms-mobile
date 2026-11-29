import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers/page_cache_provider.dart';
import '../../../shared/utils/communication_styles.dart';
import '../../notifications/providers/notification_provider.dart';

class EmployeeRequestScreen extends ConsumerStatefulWidget {
  final String initialType;
  final String? initialDate;

  const EmployeeRequestScreen({
    super.key,
    this.initialType = 'general',
    this.initialDate,
  });

  @override
  ConsumerState<EmployeeRequestScreen> createState() => _EmployeeRequestScreenState();
}

class _EmployeeRequestScreenState extends ConsumerState<EmployeeRequestScreen> {
  final _formKey = GlobalKey<FormState>();
  final _subjectCtrl = TextEditingController();
  final _messageCtrl = TextEditingController();
  final _dateCtrl = TextEditingController();

  late String _requestType;
  String _priority = 'normal';
  bool _submitting = false;
  String? _errorMsg;
  Timer? _errorTimer;

  static const _requestTypes = [
    ('general', 'General Request'),
    ('leave', 'Leave Request'),
    ('half_day', 'Half-Day Request'),
    ('attendance_query', 'Attendance Discrepancy'),
    ('payout_query', 'Payout Discrepancy'),
    ('password_reset', 'Password Reset Request'),
  ];

  @override
  void initState() {
    super.initState();
    _requestType = _requestTypes.any((e) => e.$1 == widget.initialType) ? widget.initialType : 'general';
    if (widget.initialDate != null && widget.initialDate!.isNotEmpty) {
      _dateCtrl.text = widget.initialDate!;
    }
    if (_requestType == 'attendance_query' && _subjectCtrl.text.isEmpty) {
      _subjectCtrl.text = widget.initialDate != null && widget.initialDate!.isNotEmpty
          ? 'Attendance discrepancy for ${widget.initialDate}'
          : 'Attendance discrepancy query';
    } else if (_requestType == 'payout_query' && _subjectCtrl.text.isEmpty) {
      _subjectCtrl.text = 'Payout discrepancy query';
    }
  }

  @override
  void dispose() {
    _errorTimer?.cancel();
    _subjectCtrl.dispose();
    _messageCtrl.dispose();
    _dateCtrl.dispose();
    super.dispose();
  }

  void _showError(String msg) {
    _errorTimer?.cancel();
    if (!mounted) return;
    setState(() => _errorMsg = msg);
    _errorTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _errorMsg = null);
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_dateCtrl.text) ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 1),
    );
    if (picked != null && mounted) {
      final y = picked.year.toString();
      final m = picked.month.toString().padLeft(2, '0');
      final d = picked.day.toString().padLeft(2, '0');
      setState(() => _dateCtrl.text = '$y-$m-$d');
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _submitting) return;
    final body = _messageCtrl.text.trim();
    if (RegExp(r'password\s*[:=]\s*\S+', caseSensitive: false).hasMatch(body) ||
        RegExp(r'pass@\d+', caseSensitive: false).hasMatch(body)) {
      _showError('Do not enter passwords or secrets in request messages.');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _submitting = true);

    try {
      final res = await ref.read(apiClientProvider).post(
        ApiEndpoints.requests,
        data: {
          'request_type': _requestType,
          'priority': _priority,
          'subject': _subjectCtrl.text.trim(),
          'message': body,
          if (_dateCtrl.text.trim().isNotEmpty) 'attendance_date': _dateCtrl.text.trim(),
        },
      );
      final reqCode = res['data']?['item']?['request_code']?.toString() ?? 'Submitted';
      ref.read(noticesCacheProvider.notifier).state = null;
      unawaited(ref.read(notificationNotifierProvider.notifier).refresh());

      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 3),
            content: Text('Request $reqCode sent to Administrators.'),
            backgroundColor: AppColors.success,
          ),
        );
      if (context.canPop()) {
        context.pop(true);
      } else {
        context.go('/notices');
      }
    } catch (e) {
      _showError(e is ApiException ? e.message : 'Failed to submit request. Try again.');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final reqStyle = CommunicationStyles.request;
    final showDateField =
        _requestType == 'leave' || _requestType == 'half_day' || _requestType == 'attendance_query' || _requestType == 'payout_query';

    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Locked recipient notice (Employee -> Admins only)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.adaptiveTint(context, reqStyle.lightBg, reqStyle.color),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: reqStyle.color.withValues(alpha: 0.35)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.admin_panel_settings_rounded, color: reqStyle.color, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Recipient: Administrators Only',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: colorScheme.onSurface),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Private between you and warehouse admins. Other employees cannot view your requests.',
                            style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              if (_errorMsg != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline_rounded, color: colorScheme.onErrorContainer, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(_errorMsg!, style: TextStyle(color: colorScheme.onErrorContainer, fontSize: 13)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],

              DropdownButtonFormField<String>(
                initialValue: _requestType,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Request Category',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final t in _requestTypes)
                    DropdownMenuItem(value: t.$1, child: Text(t.$2)),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _requestType = v);
                },
              ),
              const SizedBox(height: 12),

              DropdownButtonFormField<String>(
                initialValue: _priority,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Priority',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'low', child: Text('Low')),
                  DropdownMenuItem(value: 'normal', child: Text('Normal')),
                  DropdownMenuItem(value: 'high', child: Text('High')),
                  DropdownMenuItem(value: 'urgent', child: Text('Urgent')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _priority = v);
                },
              ),
              const SizedBox(height: 12),

              if (showDateField) ...[
                TextFormField(
                  controller: _dateCtrl,
                  readOnly: true,
                  onTap: _pickDate,
                  decoration: InputDecoration(
                    labelText: 'Related Date (Optional)',
                    hintText: 'Tap to select YYYY-MM-DD',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.calendar_today_rounded),
                      onPressed: _pickDate,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],

              TextFormField(
                controller: _subjectCtrl,
                maxLength: 160,
                decoration: const InputDecoration(
                  labelText: 'Subject *',
                  hintText: 'Short summary of your request',
                  border: OutlineInputBorder(),
                ),
                validator: (v) => (v == null || v.trim().length < 3) ? 'Enter a short subject (min 3 chars)' : null,
              ),
              const SizedBox(height: 8),

              TextFormField(
                controller: _messageCtrl,
                maxLines: 5,
                maxLength: 2000,
                decoration: const InputDecoration(
                  labelText: 'Message to Admin *',
                  hintText: 'Explain details clearly (never include passwords or secrets)...',
                  border: OutlineInputBorder(),
                  alignLabelWithHint: true,
                ),
                validator: (v) => (v == null || v.trim().length < 3) ? 'Enter request details (min 3 chars)' : null,
              ),
              const SizedBox(height: 16),

              SizedBox(
                height: 50,
                child: FilledButton.icon(
                  onPressed: _submitting ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: _submitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded),
                  label: Text(
                    _submitting ? 'Sending to Admin...' : 'Send Request to Admin',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
