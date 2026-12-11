import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/subtitle_preset.dart';
import '../../../core/models/video_segment.dart';
import '../../../core/providers/clipper_provider.dart';
import '../../../core/theme/app_theme.dart';

/// Subtitle preset selector & styling toggles inside [WorkspaceScreen].
class WorkspaceSubtitleTab extends ConsumerWidget {
  final VideoSegment selectedSegment;

  const WorkspaceSubtitleTab({super.key, required this.selectedSegment});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(clipperProvider);
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: ListView(
        children: [
          Text(
            'Pilih Preset Gaya Subtitle Viral',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 100,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: SubtitlePreset.presets.length,
              itemBuilder: (context, index) {
                final preset = SubtitlePreset.presets[index];
                final isActive =
                    state.subtitleStyle.fontFamily == preset.style.fontFamily;
                return GestureDetector(
                  onTap: () {
                    ref
                        .read(clipperProvider.notifier)
                        .updateSubtitleStyle(preset.style);
                  },
                  child: Container(
                    width: 130,
                    margin: const EdgeInsets.only(right: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: context.appColors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isActive
                            ? AppTheme.accentGold
                            : context.appColors.border,
                        width: 2,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(preset.icon, style: const TextStyle(fontSize: 24)),
                        const SizedBox(height: 6),
                        Text(
                          preset.name,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 16),
          const Divider(),
          SwitchListTile(
            title: const Text('Otomatis Burn Subtitle'),
            value: selectedSegment.enableSubtitles,
            activeThumbColor: AppTheme.accentGold,
            onChanged: (val) {
              ref
                  .read(clipperProvider.notifier)
                  .updateSegment(selectedSegment.copyWith(enableSubtitles: val));
            },
          ),
          SwitchListTile(
            title: const Text('Huruf Kapital (UPPERCASE)'),
            value: state.subtitleStyle.isUppercase,
            activeThumbColor: AppTheme.primaryGold,
            onChanged: (val) {
              ref
                  .read(clipperProvider.notifier)
                  .updateSubtitleStyle(
                    state.subtitleStyle.copyWith(isUppercase: val),
                  );
            },
          ),
        ],
      ),
    );
  }
}
