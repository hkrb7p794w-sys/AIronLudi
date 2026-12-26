import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import 'components.dart';

/// Wochentage als sieben Felder in einer Reihe.
class WeekdayPicker extends StatelessWidget {
  const WeekdayPicker({super.key, required this.selected, required this.onChanged});

  final Set<Weekday> selected;
  final ValueChanged<Set<Weekday>> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          for (final weekday in Weekday.values)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Semantics(
                  label: weekday.long,
                  selected: selected.contains(weekday),
                  button: true,
                  child: Material(
                    color: selected.contains(weekday) ? scheme.primary : scheme.onSurface.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => onChanged(
                        selected.contains(weekday) ? selected.difference({weekday}) : selected.union({weekday}),
                      ),
                      child: SizedBox(
                        height: 44,
                        child: Center(
                          child: CompactText(
                            weekday.short,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: selected.contains(weekday) ? scheme.onPrimary : scheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
