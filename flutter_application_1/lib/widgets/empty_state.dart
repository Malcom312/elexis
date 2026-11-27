import 'package:flutter/material.dart';

import 'elexis_brand_illustration.dart';

class EmptyState extends StatelessWidget {
  final IconData? icon;
  final String title;
  final String? subtitle;
  final bool showBrandIllustration;

  const EmptyState({
    super.key,
    this.icon,
    required this.title,
    this.subtitle,
    this.showBrandIllustration = false,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (showBrandIllustration)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cs.primaryContainer.withValues(alpha: 0.55),
                  shape: BoxShape.circle,
                ),
                child: const ElexisBrandIllustration(size: 88),
              )
            else if (icon != null)
              Icon(icon, size: 64, color: cs.primary.withValues(alpha: 0.55)),
            const SizedBox(height: 16),
            Text(
              title,
              style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 8),
              Text(
                subtitle!,
                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
