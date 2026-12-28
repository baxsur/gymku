import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/app_state.dart';
import '../core/models.dart';
import '../core/theme.dart';
import 'common.dart';

class WorkoutReminderCard extends StatelessWidget {
  const WorkoutReminderCard({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final now = DateTime.now();
    final trained = app.checkIns.any((c) => dateOnly(c.at) == today());
    final due = app.targets.where((t) =>
        t.reminder &&
        (t.days.isEmpty || t.days.contains(now.weekday)) &&
        now.hour * 60 + now.minute >= t.reminderHour * 60 + t.reminderMinute);
    if (!app.canUseGym || trained || due.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: AppCard(
        color: const Color(0xFFFFEBC8),
        child: Text(
          'Waktunya latihan: ${due.map((t) => t.name).join(', ')}',
          style: AppText.body(13, weight: FontWeight.w700),
        ),
      ),
    );
  }
}