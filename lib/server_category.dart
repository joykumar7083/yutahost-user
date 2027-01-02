import 'package:flutter/material.dart';

import 'theme.dart';

/// Hosting category + runtime egg picker, shared by the plan
/// purchase sheet and Create Server so both send the same
/// category/egg values to the backend:
///
/// - Bot Hosting ('bot') -> Python Bot ('python_bot'), main.py
/// - Flask API Hosting ('flask_api') -> Flask ('flask'),
///   app.py, or FastAPI ('fastapi'), main.py. Flask API
///   servers get a port allocated automatically; that
///   allocated port is the one shown to the user.
class EggOption {
  const EggOption({
    required this.category,
    required this.egg,
    required this.label,
    required this.hint,
    required this.icon,
  });

  final String category;
  final String egg;
  final String label;

  /// Startup file + allocated-port hint shown under the egg.
  final String hint;
  final IconData icon;
}

const List<EggOption> kEggOptions = [
  EggOption(
    category: 'bot',
    egg: 'python_bot',
    label: 'Python Bot',
    hint: 'Startup file main.py, no web port',
    icon: Icons.smart_toy_outlined,
  ),
  EggOption(
    category: 'flask_api',
    egg: 'flask',
    label: 'Flask',
    hint: 'Startup file app.py · Port allocated automatically',
    icon: Icons.api_outlined,
  ),
  EggOption(
    category: 'flask_api',
    egg: 'fastapi',
    label: 'FastAPI',
    hint: 'Startup file main.py · Port allocated automatically',
    icon: Icons.bolt_outlined,
  ),
];

/// Default egg for a category (first option in that category).
String defaultEggForCategory(String category) {
  for (final option in kEggOptions) {
    if (option.category == category) return option.egg;
  }
  return 'python_bot';
}

/// Category selector (Bot Hosting / Flask API Hosting) with the
/// egg selector filtered to that category underneath.
class CategoryEggSelector extends StatelessWidget {
  const CategoryEggSelector({
    super.key,
    required this.category,
    required this.egg,
    required this.onChanged,
    this.enabled = true,
  });

  final String category;
  final String egg;

  /// Called with the new (category, egg) pair. Changing category
  /// resets the egg to that category's default.
  final void Function(String category, String egg) onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final eggs =
        kEggOptions.where((option) => option.category == category).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Hosting type',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 13.5,
            color: AppColors.text,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _categoryCard(
                value: 'bot',
                icon: Icons.smart_toy_outlined,
                title: 'Bot Hosting',
                subtitle: 'Python / Telegram bot',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _categoryCard(
                value: 'flask_api',
                icon: Icons.api_outlined,
                title: 'Flask API Hosting',
                subtitle: 'Flask / FastAPI web API',
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        const Text(
          'Runtime',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 13.5,
            color: AppColors.text,
          ),
        ),
        const SizedBox(height: 8),
        for (final option in eggs)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _eggRow(option),
          ),
      ],
    );
  }

  Widget _categoryCard({
    required String value,
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    final selected = category == value;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: enabled
            ? () => onChanged(value, defaultEggForCategory(value))
            : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: springCurve,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: selected ? AppColors.gradient : null,
            color: selected ? null : AppColors.card,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? Colors.transparent : AppColors.cardBorder,
            ),
            boxShadow: AppColors.softShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                icon,
                size: 22,
                color: selected ? Colors.white : AppColors.blue,
              ),
              const SizedBox(height: 8),
              Text(
                title,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13.5,
                  color: selected ? Colors.white : AppColors.text,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.35,
                  color:
                      selected ? const Color(0xCCFFFFFF) : AppColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _eggRow(EggOption option) {
    final selected = egg == option.egg;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: enabled ? () => onChanged(option.category, option.egg) : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: springCurve,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.blue.withValues(alpha: 0.07)
                : AppColors.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? AppColors.blue : AppColors.cardBorder,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                option.icon,
                size: 19,
                color: selected ? AppColors.blue : AppColors.muted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      option.label,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                        color: AppColors.text,
                      ),
                    ),
                    Text(
                      option.hint,
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? AppColors.blue : AppColors.card,
                  border: Border.all(
                    color: selected ? AppColors.blue : AppColors.cardBorder,
                    width: 1.5,
                  ),
                ),
                child: selected
                    ? const Icon(Icons.check, color: Colors.white, size: 14)
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
