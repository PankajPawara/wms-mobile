import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';

class CategoryStyle {
  final String key;
  final String label;
  final IconData icon;
  final Color color;
  final Color lightBg;

  const CategoryStyle({
    required this.key,
    required this.label,
    required this.icon,
    required this.color,
    required this.lightBg,
  });
}

class PriorityStyle {
  final String key;
  final String label;
  final IconData icon;
  final Color color;
  final Color lightBg;

  const PriorityStyle({
    required this.key,
    required this.label,
    required this.icon,
    required this.color,
    required this.lightBg,
  });
}

class CommunicationStyles {
  CommunicationStyles._();

  static const announcement = CategoryStyle(
    key: 'announcement',
    label: 'Announcement',
    icon: Icons.campaign_rounded,
    color: Color(0xFF7C3AED),
    lightBg: Color(0xFFF3E8FF),
  );

  static const notice = CategoryStyle(
    key: 'notice',
    label: 'Notice',
    icon: Icons.description_rounded,
    color: Color(0xFF2563EB),
    lightBg: Color(0xFFDBEAFE),
  );

  static const update = CategoryStyle(
    key: 'update',
    label: 'Update',
    icon: Icons.sync_rounded,
    color: Color(0xFF0D9488),
    lightBg: Color(0xFFCCFBF1),
  );

  static const event = CategoryStyle(
    key: 'event',
    label: 'Event',
    icon: Icons.event_rounded,
    color: Color(0xFFD97706),
    lightBg: Color(0xFFFFEDD5),
  );

  static const request = CategoryStyle(
    key: 'request',
    label: 'Request',
    icon: Icons.inbox_rounded,
    color: Color(0xFFE11D48),
    lightBg: Color(0xFFFFE4E6),
  );

  static CategoryStyle category(String? raw) {
    final k = (raw ?? 'announcement').toLowerCase().trim();
    return switch (k) {
      'notice' => notice,
      'update' || 'location' => update,
      'event' => event,
      'request' => request,
      _ => announcement,
    };
  }

  static PriorityStyle priority(String? raw) {
    final k = (raw ?? 'normal').toLowerCase().trim();
    return switch (k) {
      'low' => const PriorityStyle(
          key: 'low',
          label: 'Low',
          icon: Icons.arrow_downward_rounded,
          color: Color(0xFF475569),
          lightBg: Color(0xFFF1F5F9),
        ),
      'high' || 'important' => const PriorityStyle(
          key: 'high',
          label: 'High',
          icon: Icons.warning_amber_rounded,
          color: Color(0xFFB45309),
          lightBg: Color(0xFFFEF3C7),
        ),
      'urgent' => const PriorityStyle(
          key: 'urgent',
          label: 'Urgent',
          icon: Icons.error_outline_rounded,
          color: Color(0xFFB91C1C),
          lightBg: Color(0xFFFEE2E2),
        ),
      _ => const PriorityStyle(
          key: 'normal',
          label: 'Normal',
          icon: Icons.remove_rounded,
          color: Color(0xFF334155),
          lightBg: Color(0xFFE2E8F0),
        ),
    };
  }

  static (String label, Color color) requestStatus(String? raw) {
    final k = (raw ?? 'new').toLowerCase().trim();
    return switch (k) {
      'in_review' => ('In Review', const Color(0xFFB45309)),
      'responded' => ('Responded', AppColors.primary),
      'resolved' => ('Resolved', AppColors.success),
      'closed' => ('Closed', const Color(0xFF475569)),
      _ => ('New', const Color(0xFF2563EB)),
    };
  }

  static String requestTypeLabel(String? raw) {
    return switch ((raw ?? 'general').toLowerCase().trim()) {
      'leave' => 'Leave Request',
      'half_day' => 'Half-Day Request',
      'attendance_query' => 'Attendance Discrepancy',
      'payout_query' => 'Payout Discrepancy',
      'password_reset' => 'Password Reset',
      _ => 'General Request',
    };
  }
}
