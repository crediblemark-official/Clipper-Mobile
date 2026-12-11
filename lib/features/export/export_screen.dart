import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/providers/clipper_provider.dart';
import '../../core/theme/app_theme.dart';

class ExportScreen extends ConsumerStatefulWidget {
  const ExportScreen({super.key});

  @override
  ConsumerState<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends ConsumerState<ExportScreen> {
  VideoPlayerController? _exportedVideoController;
  String? _currentLoadedPath;
  int _selectedClipIndex = 0;

  @override
  void dispose() {
    _exportedVideoController?.dispose();
    super.dispose();
  }

  void _initExportedPlayer(String path) {
    if (_currentLoadedPath == path && _exportedVideoController != null) return;
    _currentLoadedPath = path;
    _exportedVideoController?.dispose();
    _exportedVideoController = null;

    final file = File(path);
    if (file.existsSync() && file.lengthSync() > 1024) {
      _exportedVideoController = VideoPlayerController.file(file)
        ..initialize()
            .then((_) {
              if (mounted) setState(() {});
              _exportedVideoController?.play();
              _exportedVideoController?.setLooping(true);
            })
            .catchError((e) {
              debugPrint('Gagal memuat player: $e');
            });
    }
  }

  Future<Directory> _resolveWritableDirectory() async {
    if (Platform.isAndroid) {
      try {
        final storageStatus = await Permission.storage.status;
        if (!storageStatus.isGranted && !storageStatus.isPermanentlyDenied) {
          await Permission.storage.request();
        }
      } catch (_) {}

      // Direct writes to /storage/emulated/0/Download only work on Android <= 10
      // or when legacy storage access is granted. Probe writeability safely
      // before using it so Android 11+ (Scoped Storage) falls back cleanly.
      final publicDownload = Directory('/storage/emulated/0/Download/ClipperAI');
      try {
        if (!await publicDownload.exists()) {
          await publicDownload.create(recursive: true);
        }
        final probe = File('${publicDownload.path}/.write_test');
        await probe.writeAsString('ok');
        await probe.delete();
        return publicDownload;
      } catch (_) {}

      final external = await getExternalStorageDirectory();
      if (external != null) {
        final outDir = Directory('${external.path}/Movies');
        if (!await outDir.exists()) {
          await outDir.create(recursive: true);
        }
        return outDir;
      }
    }
    final docs = await getApplicationDocumentsDirectory();
    final outDir = Directory('${docs.path}/ClipperAI');
    if (!await outDir.exists()) {
      await outDir.create(recursive: true);
    }
    return outDir;
  }

  Future<void> _saveVideoToGallery(String? sourcePath) async {
    if (sourcePath == null || sourcePath.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Berkas video belum siap untuk disimpan.'),
        ),
      );
      return;
    }

    try {
      final sourceFile = File(sourcePath);
      if (!await sourceFile.exists()) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Berkas video tidak ditemukan di penyimpanan.'),
          ),
        );
        return;
      }

      if (Platform.isAndroid || Platform.isIOS) {
        try {
          var hasPerm = await Gal.hasPermission(toAlbum: true);
          if (!hasPerm) {
            hasPerm = await Gal.requestPermission(toAlbum: true);
          }
          if (hasPerm) {
            await Gal.putVideo(sourcePath, album: 'ClipperAI');
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                backgroundColor: AppTheme.accentGold,
                content: Text(
                  '✓ Video berhasil disimpan ke Galeri (Album ClipperAI)!',
                  style: TextStyle(
                    color: Colors.black,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            );
            return;
          }
        } catch (e) {
          debugPrint('[export] Gal.putVideo fallback: $e');
        }
      }

      final targetDir = await _resolveWritableDirectory();
      final fileName = 'ClipperAI_${DateTime.now().millisecondsSinceEpoch}.mp4';
      final targetPath = '${targetDir.path}/$fileName';

      await sourceFile.copy(targetPath);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppTheme.accentGold,
          content: Text(
            '✓ Video berhasil disimpan!\nPath: $targetPath',
            style: const TextStyle(
              color: Colors.black,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Gagal menyimpan video: $e')));
    }
  }

  Future<void> _shareExportedVideo(String? sourcePath) async {
    if (sourcePath == null || sourcePath.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Berkas video belum siap untuk dibagikan.'),
        ),
      );
      return;
    }
    final file = File(sourcePath);
    if (!await file.exists()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Berkas video tidak ditemukan.')),
      );
      return;
    }
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(sourcePath)],
        title: 'Bagikan Klip AI Shorts/Reels',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(clipperProvider);
    final batchPaths = state.lastExportedPaths.isNotEmpty
        ? state.lastExportedPaths
        : (state.lastExportedPath != null
              ? [state.lastExportedPath!]
              : const <String>[]);
    final safeIndex = batchPaths.isEmpty
        ? 0
        : _selectedClipIndex.clamp(0, batchPaths.length - 1);
    final activePath = batchPaths.isNotEmpty ? batchPaths[safeIndex] : null;

    if (activePath != null && _currentLoadedPath != activePath) {
      _initExportedPlayer(activePath);
    }

    return PopScope(
      canPop: !state.isRendering,
      child: Scaffold(
      appBar: AppBar(
        title: const Text('Export Video Short'),
        automaticallyImplyLeading: !state.isRendering,
      ),
      body: state.isRendering
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32.0),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const CircularProgressIndicator(
                      color: AppTheme.accentGold,
                      strokeWidth: 6,
                    ),
                    const SizedBox(height: 32),
                    Text(
                      'Merender Video Short 9:16...',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      state.statusMessage,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 24),
                    LinearProgressIndicator(
                      value: state.renderProgress > 0
                          ? state.renderProgress
                          : null,
                      color: AppTheme.accentGold,
                      backgroundColor: context.appColors.surfaceMuted,
                    ),
                    const SizedBox(height: 24),
                    OutlinedButton.icon(
                      onPressed: () =>
                          ref.read(clipperProvider.notifier).cancelActiveJob(),
                      icon: const Icon(Icons.close_rounded),
                      label: const Text('Batalkan Render'),
                    ),
                  ],
                ),
              ),
            )
          : (activePath == null || !File(activePath).existsSync())
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      size: 72,
                      color: Colors.redAccent,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Render Video Gagal',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      state.statusMessage.isNotEmpty
                          ? state.statusMessage
                          : 'Terjadi kesalahan saat memotong atau memproses video.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 24),
                    ElevatedButton.icon(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Coba Lagi di Editor'),
                    ),
                  ],
                ),
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(
                    Icons.check_circle_outline_rounded,
                    size: 80,
                    color: AppTheme.accentGold,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Render Selesai!',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    batchPaths.length > 1
                        ? 'Video short Anda (${batchPaths.length} klip) telah berhasil dipotong.'
                        : 'Video short Anda telah berhasil dipotong dan diringkas.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  if (batchPaths.length > 1) ...[
                    const SizedBox(height: 16),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (var i = 0; i < batchPaths.length; i++) ...[
                            ChoiceChip(
                              label: Text('Klip #${i + 1}'),
                              selected: safeIndex == i,
                              selectedColor: AppTheme.primaryGold,
                              labelStyle: TextStyle(
                                color: safeIndex == i
                                    ? Colors.black
                                    : context.appColors.textSecondary,
                                fontWeight: safeIndex == i
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                              onSelected: (selected) {
                                if (selected) {
                                  setState(() => _selectedClipIndex = i);
                                }
                              },
                            ),
                            if (i + 1 < batchPaths.length)
                              const SizedBox(width: 8),
                          ],
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),

                  // Player Preview of Exported Short
                  if (_exportedVideoController != null &&
                      _exportedVideoController!.value.isInitialized)
                    Center(
                      child: Container(
                        height: 380,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: AppTheme.accentGold,
                            width: 2,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: AspectRatio(
                            aspectRatio:
                                _exportedVideoController!.value.aspectRatio,
                            child: VideoPlayer(_exportedVideoController!),
                          ),
                        ),
                      ),
                    ),

                  const SizedBox(height: 24),
                  Text(
                    'Bagikan Langsung Ke Media Sosial:',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: context.appColors.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _ShareActionChip(
                        icon: Icons.video_library_rounded,
                        label: 'TikTok',
                        color: const Color(0xFFFE2C55),
                        onTap: () => _shareExportedVideo(activePath),
                      ),
                      _ShareActionChip(
                        icon: Icons.camera_alt_rounded,
                        label: 'Reels',
                        color: const Color(0xFFE1306C),
                        onTap: () => _shareExportedVideo(activePath),
                      ),
                      _ShareActionChip(
                        icon: Icons.play_arrow_rounded,
                        label: 'Shorts',
                        color: const Color(0xFFFF0000),
                        onTap: () => _shareExportedVideo(activePath),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton.icon(
                    onPressed: () => _saveVideoToGallery(activePath),
                    icon: const Icon(Icons.download_done_rounded),
                    label: const Text('Simpan ke Galeri / Penyimpanan'),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                    },
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Kembali ke Workspace Editor'),
                  ),
                ],
              ),
            ),
      ),
    );
  }
}

class _ShareActionChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _ShareActionChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
