import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/clipper_provider.dart';
import '../../../core/theme/app_theme.dart';

/// Non-dismissible modal shown while re-running the AI highlight pipeline.
class ReanalyzeDialog extends ConsumerWidget {
  const ReanalyzeDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(clipperProvider);
    return Dialog(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(
              color: AppTheme.primaryGold,
              strokeWidth: 4,
            ),
            const SizedBox(height: 20),
            Text(
              state.statusMessage,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (state.analysisProgress > 0) ...[
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: state.analysisProgress,
                  minHeight: 6,
                  backgroundColor: context.appColors.surfaceMuted,
                  color: AppTheme.primaryGold,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
