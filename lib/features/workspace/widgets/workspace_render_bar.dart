import 'package:flutter/material.dart';

import '../../../core/models/video_segment.dart';
import '../../../core/theme/app_theme.dart';

/// Thumb-zone render action bar docked at the bottom of [WorkspaceScreen].
class WorkspaceRenderBar extends StatelessWidget {
  final VideoSegment selectedSegment;
  final int totalSegments;
  final VoidCallback onRenderSelected;
  final VoidCallback onRenderAll;

  const WorkspaceRenderBar({
    super.key,
    required this.selectedSegment,
    required this.totalSegments,
    required this.onRenderSelected,
    required this.onRenderAll,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: context.appColors.surface,
        border: Border(top: BorderSide(color: context.appColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: double.infinity,
              height: 48,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: AppTheme.neonGradient,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: ElevatedButton.icon(
                  onPressed: onRenderSelected,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                  ),
                  icon: const Icon(
                    Icons.movie_creation_outlined,
                    color: Colors.black,
                  ),
                  label: Text(
                    'Render Short (9:16) - ${selectedSegment.clipDuration.inSeconds}d',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: Colors.black,
                    ),
                  ),
                ),
              ),
            ),
            if (totalSegments > 1) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: OutlinedButton.icon(
                  onPressed: onRenderAll,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.primaryGold,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: const BorderSide(color: AppTheme.primaryGold),
                    ),
                  ),
                  icon: const Icon(Icons.layers_outlined, size: 20),
                  label: Text(
                    'Render Semua Segmen ($totalSegments)',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
