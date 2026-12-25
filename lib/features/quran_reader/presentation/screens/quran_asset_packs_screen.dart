import 'package:my_flutter_app/core/services/reader_analytics_service.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../app/app_theme.dart';
import '../../../../app/reader_localization.dart';
import '../../../../app/reader_messages.dart';
import '../../data/services/quran_offline_pack_service.dart';
import '../../domain/models/quran_asset_pack_download.dart';
import '../../domain/models/reader_settings.dart';
import '../controllers/quran_reader_controller.dart';
import '../widgets/app_page_header.dart';

class QuranAssetPacksScreen extends StatelessWidget {
  const QuranAssetPacksScreen({
    super.key,
    required this.controller,
  });

  final QuranReaderController controller;

  Future<void> _downloadPack(
      BuildContext context, MushafEdition edition) async {
    final activeDownload = controller.activeOfflineDownloadEdition;
    if (activeDownload != null && activeDownload != edition) {
      final shouldDownload = await showDialog<bool>(
            context: context,
            builder: (context) {
              return AlertDialog(
                title: Text(tr(context, 'Download another edition?')),
                content: Text(
                  ReaderMessages.of(context).alreadyDownloadingStartAnother(
                    tr(context, activeDownload.label),
                    tr(context, edition.label),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: ReaderAnalyticsService.instance.action('quran_asset_packs_screen.on_pressed', () => Navigator.of(context).pop(false)),
                    child: Text(tr(context, 'Cancel')),
                  ),
                  FilledButton(
                    onPressed: ReaderAnalyticsService.instance.action('quran_asset_packs_screen.on_pressed_2', () => Navigator.of(context).pop(true)),
                    child: Text(tr(context, 'Download')),
                  ),
                ],
              );
            },
          ) ??
          false;
      if (!shouldDownload || !context.mounted) {
        return;
      }
    }

    final preview = controller.offlineDownloadPreview(edition);
    final proceed = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
      title: Text(tr(dialog, 'Before downloading')),
      content: FutureBuilder<({int? downloadBytes, int? availableBytes})>(future: preview, builder: (context, snapshot) =>
        Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr(context, edition.label)), const SizedBox(height: 12),
          if (snapshot.connectionState != ConnectionState.done) const LinearProgressIndicator(),
          Text(tr(context, 'Download size: {size}', args: {'size': snapshot.data?.downloadBytes == null ? tr(context, 'Unavailable') : _formatPackBytes(snapshot.data!.downloadBytes!)})),
          Text(tr(context, 'Available storage: {size}', args: {'size': snapshot.data?.availableBytes == null ? tr(context, 'Unavailable') : _formatPackBytes(snapshot.data!.availableBytes!)})),
          if (snapshot.data?.availableBytes != null && snapshot.data?.downloadBytes != null &&
              snapshot.data!.availableBytes! < snapshot.data!.downloadBytes!)
            Semantics(liveRegion: true, child: Text(tr(context, 'Storage is low. The archive may not fit; extra space is also needed for extraction.'), style: TextStyle(color: Theme.of(context).colorScheme.error))),
          if (kIsWeb) Text(tr(context, 'Browser storage is an estimate and may be cleared by the browser.')),

          const SizedBox(height: 12), Text(tr(context, 'Extra space is needed to extract the Quran pages. Resume may use already saved data.')),
        ])),
      actions: [TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(tr(dialog, 'Cancel'))),
        TextButton.icon(icon: const Icon(Icons.storage_outlined), label: Text(tr(dialog, 'Manage storage')), onPressed: () {
          Navigator.pop(dialog, false);
          showModalBottomSheet<void>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => SafeArea(child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: _DownloadStorageCard(controller: controller))));
        }),
        FilledButton(onPressed: () async { await preview; if (dialog.mounted) Navigator.pop(dialog, true); }, child: Text(tr(dialog, 'Download')))],
    ));
    if (proceed != true || !context.mounted) return;
    await downloadEdition(context, controller, edition,
        repair: controller.isOfflinePackDownloaded(edition));
  }

  static Future<void> downloadEdition(BuildContext context,
      QuranReaderController controller, MushafEdition edition, {bool repair = false}) async {
    if (controller.isOfflinePackDownloading(edition) ||
        (!repair && controller.isMushafEditionStoredOffline(edition))) return;
    try {
      await controller.downloadOfflineEditionPack(edition, repair: repair);
      if (!context.mounted) return;
      if (controller.isOfflinePackDownloading(edition)) return;
      if (controller.isOfflinePackPaused(edition)) {
        throw StateError('Download paused.');
      }
      if (!controller.isOfflinePackDownloaded(edition)) {
        throw StateError('Edition was not saved.');
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ReaderMessages.of(context).editionReadyOffline(tr(context, edition.label)))),
      );
    } catch (error) {
      if (!context.mounted) return;
      final message = _downloadErrorMessage(error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(context, message)),
          action: message.startsWith('Download paused') || message == 'Download cancelled.' ? null
              : SnackBarAction(label: tr(context, 'Retry'), onPressed: () => unawaited(downloadEdition(context, controller, edition, repair: repair)))),
      );
    }
  }

  static String _downloadErrorMessage(Object error) {
    final message = error.toString().toLowerCase();
    if (message.contains('background download')) return 'Background download in progress.';
    if (message.contains('quota') || message.contains('no space') || message.contains('disk full')) return 'Not enough storage. Free some space, then retry the download.';
    if (message.contains('paused')) return 'Download paused. Saved data is kept for resume.';
    if (message.contains('wi-fi-only')) return 'Wi-Fi-only downloads are enabled. Connect to Wi-Fi to continue.';
    if (message.contains('cancelled') ||
        message.contains('canceled') ||
        message.contains('request cancelled') ||
        message.contains('request canceled') ||
        message.contains('manually cancelled') ||
        message.contains('manually canceled') ||
        message.contains('dioexceptiontype.cancel')) {
      return 'Download cancelled.';
    }
    final looksOffline = message.contains('connection error') ||
        message.contains('socketexception') ||
        message.contains('failed host lookup') ||
        message.contains('could not resolve host') ||
        message.contains('network is unreachable') ||
        message.contains('connection refused') ||
        message.contains('connection timed out') ||
        message.contains('receivetimeoutexception') ||
        message.contains('sendtimeoutexception') ||
        message.contains('connectiontimeoutexception');

    if (looksOffline) {
      return 'Please connect to Wi-Fi and try again.';
    }
    return 'Download failed. Please try again.';
  }

  Future<void> _deletePack(BuildContext context, MushafEdition edition) async {
    try {
      await controller.removeOfflineEditionPack(edition);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ReaderMessages.of(context).editionPackDeleted(tr(context, edition.label)))),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(context, 'Delete failed: $error'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ReaderAnalyticsScreen(name: 'quran_asset_packs', child: AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        controller.settingsListenable,
        controller.experienceListenable,
      ]),
      builder: (context, _) {
        final settings = controller.settings;
        final experience = controller.experienceSettings;
        final themeData = settings.nightMode
            ? AppTheme.dark(
                highContrast: experience.highContrastMode,
                largerText: experience.largerTextMode,
              )
            : AppTheme.light(
                highContrast: experience.highContrastMode,
                largerText: experience.largerTextMode,
              );

        return Theme(
          data: themeData,
          child: Scaffold(
            // Zero-height bar: keeps the status bar styling and top inset
            // while the hero header in the body carries title and back.
            appBar: AppBar(toolbarHeight: 0, automaticallyImplyLeading: false),
            body: SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      16,
                      12,
                      16,
                      0,
                    ),
                    child: AppPageHeader(
                      title: tr(context, 'Asset Packs'),
                      icon: Icons.cloud_download_outlined,
                      compact: true,
                      onBack: AppPageHeader.popAction(context),
                    ),
                  ),
                  Expanded(
                    child: _AssetPackList(
                      controller: controller,
                      onDownload: _downloadPack,
                      onDelete: _deletePack,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ));
  }
}

class _BackgroundEditions extends StatefulWidget {
  const _BackgroundEditions({required this.controller});
  final QuranReaderController controller;
  @override
  State<_BackgroundEditions> createState() => _BackgroundEditionsState();
}

class _BackgroundEditionsState extends State<_BackgroundEditions> {
  final _states = <String, String>{};
  Timer? _poll;
  bool _busy = false;
  List<QuranZipAssetPack> get _packs => MushafEdition.values
      .map(widget.controller.zipPackForEdition).whereType<QuranZipAssetPack>()
      .where(QuranOfflinePackService.supportsBackgroundZip).toList();

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _refresh({QuranZipAssetPack? selected, String action = 'status'}) async {
    if (_busy) return;
    _busy = true;
    _poll?.cancel();
    try {
      for (final pack in _packs) {
        if (!mounted) return;
        final state = await QuranOfflinePackService.backgroundZip(pack,
            pack.url == selected?.url ? action : 'status');
        if (!mounted) return;
        _states[pack.url] = state;
        if (state == 'ready' && ModalRoute.of(context)?.isCurrent == true &&
            !widget.controller.hasActiveOfflinePackDownloads &&
            !widget.controller.isMushafEditionStoredOffline(pack.edition)) {
          await QuranAssetPacksScreen.downloadEdition(context, widget.controller, pack.edition);
          if (!mounted) return;
          _states[pack.url] = await QuranOfflinePackService.backgroundZip(pack, 'status');
        }
      }
    } finally {
      _busy = false;
      if (mounted) {
        setState(() {});
        if (_states.containsValue('waiting')) {
          _poll = Timer(const Duration(seconds: 4), _refresh);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final packs = _packs.where((p) => !widget.controller.isMushafEditionStoredOffline(p.edition) ||
        const ['waiting', 'ready'].contains(_states[p.url])).toList();
    if (packs.isEmpty) return const SizedBox.shrink();
    return ExpansionTile(title: Text(tr(context, 'Background downloads · Wi-Fi')),
      onExpansionChanged: (open) { if (open) _refresh(); },
      children: [
        Text(tr(context, 'Android downloads the ZIP. Open Asset Packs again to verify and install it.')),
        for (final pack in packs) Builder(builder: (context) {
          final state = _states[pack.url];
          final active = state == 'waiting' || state == 'ready';
          return ListTile(title: Text(tr(context, pack.edition.label)),
            subtitle: Text(tr(context, state == 'waiting' ? 'Background download in progress.'
                : state == 'ready' ? 'Ready' : state == 'failed' || state == 'error'
                    ? 'Download failed. Please try again.' : 'Download')),
            trailing: IconButton(tooltip: tr(context, active ? 'Cancel' : 'Download'),
              icon: Icon(active ? Icons.cancel_outlined : Icons.download_outlined),
              onPressed: widget.controller.isOfflinePackDownloading(pack.edition) ? null :
                () => _refresh(selected: pack, action: active ? 'clear' : 'start')));
        }),
      ]);
  }
}

class _AssetPackList extends StatefulWidget {
  const _AssetPackList({
    required this.controller,
    required this.onDownload,
    required this.onDelete,
  });

  final QuranReaderController controller;
  final Future<void> Function(BuildContext context, MushafEdition edition)
      onDownload;
  final Future<void> Function(BuildContext context, MushafEdition edition)
      onDelete;

  @override
  State<_AssetPackList> createState() => _AssetPackListState();
}

class _AssetPackListState extends State<_AssetPackList> {
  static const Duration _minimumRefreshGap = Duration(milliseconds: 120);

  Timer? _refreshTimer;
  final _samples = <MushafEdition, (DateTime, int)>{};
  String? _progressText(MushafEdition edition, QuranPackTransferProgress? transfer, QuranPartialAssetPack? partial) {
    final label = _transferLabel(transfer, partial);
    if (transfer == null || transfer.phase != QuranPackTransferPhase.downloading) {
      _samples.remove(edition);
      return label;
    }
    final now = DateTime.now();
    final bytes = transfer.receivedBytes;
    final start = _samples.putIfAbsent(edition, () => (now, bytes));
    final elapsed = now.difference(start.$1).inMilliseconds;
    if (bytes < start.$2 || elapsed < 0) _samples[edition] = (now, bytes);
    if (elapsed < 1000 || bytes <= start.$2) return label;
    final rate = ((bytes - start.$2) * 1000 / elapsed).round();
    if (rate <= 0) return label;
    final total = transfer.totalBytes;
    final speed = '${_formatPackBytes(rate)}/s';
    if (total == null || total <= bytes) return '$label · $speed';
    final seconds = ((total - bytes) / rate).ceil();
    return '$label · $speed · ≈ ${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }
  DateTime _lastRefreshAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_handleControllerChange);
    unawaited(widget.controller.refreshDownloadStorage().catchError((Object _) {}));
  }

  @override
  void didUpdateWidget(covariant _AssetPackList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) {
      return;
    }
    oldWidget.controller.removeListener(_handleControllerChange);
    _refreshTimer?.cancel();
    widget.controller.addListener(_handleControllerChange);
    unawaited(widget.controller.refreshDownloadStorage().catchError((Object _) {}));
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleControllerChange);
    _refreshTimer?.cancel();
    super.dispose();
  }

  void _handleControllerChange() {
    if (!mounted) {
      return;
    }
    final now = DateTime.now();
    final elapsed = now.difference(_lastRefreshAt);
    if (elapsed >= _minimumRefreshGap) {
      _refreshTimer?.cancel();
      _refreshTimer = null;
      _refreshNow();
      return;
    }
    _refreshTimer ??= Timer(_minimumRefreshGap - elapsed, _refreshNow);
  }

  void _refreshNow() {
    if (!mounted) {
      return;
    }
    _lastRefreshAt = DateTime.now();
    _refreshTimer?.cancel();
    _refreshTimer = null;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final packs = widget.controller.offlineEditionPacks;
    final showCancelAll = widget.controller.hasActiveOfflinePackDownloads;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      itemCount: packs.length + 1 + (showCancelAll ? 1 : 0),
      cacheExtent: 360,
      addAutomaticKeepAlives: false,
      addRepaintBoundaries: true,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(children: [
              _DownloadStorageCard(controller: widget.controller),
              if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
                _BackgroundEditions(controller: widget.controller),
            ]),
          );
        }
        if (showCancelAll && index == 1) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _CancelAllDownloadsTile(
              onCancelAll: widget.controller.cancelAllOfflinePackDownloads,
            ),
          );
        }
        final packIndex = index - 1 - (showCancelAll ? 1 : 0);
        final pack = packs[packIndex];
        final bottomPadding = packIndex == packs.length - 1 ? 0.0 : 12.0;
        final edition = pack.edition;
        final isDownloading = widget.controller.isOfflinePackDownloading(
          edition,
        );
        final isReady = widget.controller.isOfflinePackDownloaded(edition);
        final isPaused = widget.controller.isOfflinePackPaused(edition);
        final partial = widget.controller.partialOfflinePackForEdition(edition);
        final transfer = widget.controller.transferProgressForEdition(edition);
        final isBuiltIn = widget.controller.isBundledPackForEdition(edition);
        final canDownload = !isDownloading && (isBuiltIn
            ? kIsWeb && !isReady
            : widget.controller.hasDownloadablePackForEdition(edition));
        final canDelete = isReady && !isBuiltIn && !isDownloading;
        final progress = widget.controller.offlinePackProgressForEdition(
          edition,
        );
        final statusLabel = isDownloading
            ? switch (transfer?.phase) {
                QuranPackTransferPhase.extracting => 'Verifying & extracting',
                QuranPackTransferPhase.publishing => 'Saving offline pack',
                _ => 'Downloading ${(progress * 100).round()}%',
              }
            : isPaused ? 'Paused'
            : isBuiltIn
                ? kIsWeb ? (isReady ? 'Available offline' : 'Bundled edition · Browser cache required') : 'Built-in · Available offline'
                : isReady
                    ? 'Available offline'
                : 'Not downloaded';

        return Padding(
          padding: EdgeInsets.only(bottom: bottomPadding),
          child: RepaintBoundary(
            child: _AssetPackTile(
              edition: edition,
              statusLabel: statusLabel,
              subtitle: widget.controller.adminPackSubtitleForEdition(edition),
              progress: isDownloading ? progress : null,
              isDownloading: isDownloading,
              isPaused: isPaused,
              isReady: isReady,
              restartRequired: partial?.canResume == false,
              transferLabel: _progressText(edition, transfer, partial),
              onDownload: isDownloading
                  ? () => widget.controller.pauseOfflineEditionPackDownload(edition)
                  : canDownload ? () async {
                      if (isReady && !isPaused) {
                        final repair = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
                          title: Text(tr(dialog, 'Repair offline edition?')),
                          content: Text(tr(dialog, 'The pack will be downloaded or verified again. Reading progress and bookmarks will stay saved.')),
                          actions: [TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(tr(dialog, 'Cancel'))),
                            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text(tr(dialog, 'Repair')))],
                        ));
                        if (repair != true || !context.mounted) return;
                      }
                      if (isBuiltIn && kIsWeb) {
                        await QuranAssetPacksScreen.downloadEdition(context, widget.controller, edition);
                      } else {
                        await widget.onDownload(context, edition);
                      }
                    } : null,
              onCancelDownload: isDownloading
                  ? () => widget.controller.cancelOfflineEditionPackDownload(edition)
                  : isPaused ? () async {
                      try {
                        await widget.controller.discardPausedOfflineEditionPack(edition);
                      } catch (error) {
                        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(tr(context, 'Unable to remove partial download.'))),
                        );
                      }
                    } : null,
              onDelete:
                  canDelete ? () => widget.onDelete(context, edition) : null,
            ),
          ),
        );
      },
    );
  }
}

class _AssetPackTile extends StatelessWidget {
  const _AssetPackTile({
    required this.edition,
    required this.statusLabel,
    required this.subtitle,
    required this.isDownloading,
    required this.isPaused,
    required this.isReady,
    required this.restartRequired,
    required this.transferLabel,
    required this.onDownload,
    required this.onCancelDownload,
    required this.onDelete,
    this.progress,
  });

  final MushafEdition edition;
  final String statusLabel;
  final String subtitle;
  final bool isDownloading;
  final bool isPaused;
  final bool isReady;
  final bool restartRequired;
  final String? transferLabel;
  final VoidCallback? onDownload;
  final VoidCallback? onCancelDownload;
  final VoidCallback? onDelete;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final progressValue = progress;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(AppRadii.md),
        boxShadow: AppDecor.of(context).cardShadow,
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor:
                      theme.colorScheme.primary.withValues(alpha: 0.12),
                  child: Text(
                    tr(context, edition.shortLabel),
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(context, edition.label),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        tr(context, statusLabel),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isReady && !isDownloading && !isPaused && onDownload != null)
                  IconButton(
                    tooltip: tr(context, 'Repair offline edition?'),
                    onPressed: onDownload,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                IconButton(
                  tooltip: tr(context, 'Delete pack'),
                  onPressed: ReaderAnalyticsService.instance.action('quran_asset_packs_screen.on_pressed_3', onDelete),
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              tr(context, subtitle).replaceFirst(edition.bestUseLabel, tr(context, edition.bestUseLabel)),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: AppTheme.scriptLineHeight(1.35),
              ),
            ),
            if (transferLabel != null) ...[
              const SizedBox(height: 8),
              Text(tr(context, transferLabel!), style: theme.textTheme.labelMedium),
            ],
            if (progressValue != null) ...[
              const SizedBox(height: 12),
              Semantics(
                container: true,
                child: LinearProgressIndicator(
                  value: progressValue <= 0 || progressValue >= 1
                      ? null
                      : progressValue,
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ],
            if (isDownloading || isPaused || (!isReady && onDownload != null)) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: ReaderAnalyticsService.instance.action('quran_asset_packs_screen.on_pressed_4', onDownload),
                    icon: Icon(
                      isDownloading
                          ? Icons.pause_rounded
                          : isPaused ? Icons.play_arrow_rounded : Icons.download_rounded,
                    ),
                    label: Text(tr(context, isDownloading ? 'Pause' : isPaused ? (restartRequired ? 'Restart' : 'Resume') : 'Download')),
                  ),
                ),
                if (onCancelDownload != null) ...[
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: ReaderAnalyticsService.instance.action('quran_asset_packs_screen.on_pressed_5', onCancelDownload),
                    icon: const Icon(Icons.close_rounded),
                    label: Text(tr(context, 'Cancel')),
                  ),
                ],
              ],
            ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CancelAllDownloadsTile extends StatelessWidget {
  const _CancelAllDownloadsTile({
    required this.onCancelAll,
  });

  final VoidCallback onCancelAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: theme.colorScheme.error.withValues(alpha: 0.28),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(
              Icons.downloading_rounded,
              color: theme.colorScheme.error,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                tr(context, 'Downloads are running'),
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: ReaderAnalyticsService.instance.action('quran_asset_packs_screen.on_pressed_6', onCancelAll),
              icon: const Icon(Icons.close_rounded),
              label: Text(tr(context, 'Cancel all')),
            ),
          ],
        ),
      ),
    );
  }
}

String _formatPackBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String? _transferLabel(QuranPackTransferProgress? transfer, QuranPartialAssetPack? partial) {
  final received = transfer?.receivedBytes ?? partial?.receivedBytes;
  if (received == null) return null;
  final total = transfer?.totalBytes ?? partial?.totalBytes;
  return total == null || total <= 0
      ? _formatPackBytes(received)
      : '${_formatPackBytes(received)} / ${_formatPackBytes(total)}';
}

class _DownloadStorageCard extends StatelessWidget {
  const _DownloadStorageCard({required this.controller});
  final QuranReaderController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final info = controller.packStorageInfo;
    final quota = info?.browserQuotaBytes;
    final usage = info?.browserUsageBytes;
    final free = controller.availableStorageBytes ??
        (quota != null && usage != null ? (quota - usage).clamp(0, quota) : null);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr(context, 'Storage & downloads'), style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(tr(context, kIsWeb ? 'Reading editions available: {ready}/{total}' : 'Offline editions ready: {ready}/{total}', args: {
            'ready': controller.offlineEditionPacks.where((pack) =>
              controller.isBundledPackForEdition(pack.edition) ||
              (controller.isOfflinePackDownloaded(pack.edition) &&
               !controller.isOfflinePackDownloading(pack.edition) &&
               !controller.isOfflinePackPaused(pack.edition))).length,
            'total': controller.offlineEditionPacks.length,
          })),
          const SizedBox(height: 8),
          Text(tr(context, kIsWeb ? 'The website needs a first online visit to save pages. Offline reading depends on the browser cache; avoid clearing site data.' : 'The 16-line Quran is built in. No download or internet is needed. Other editions need a one-time download for offline reading.'),
            style: theme.textTheme.bodySmall),
          const SizedBox(height: 6),
          Text(tr(context, 'Downloaded pages open automatically without internet.'),
            style: theme.textTheme.bodySmall),
          const SizedBox(height: 8),
          if (info == null)
            Text(tr(context, 'Checking storage…'))
          else if (kIsWeb) ...[
            if (usage != null && usage > 0)
              Text(tr(context, 'Site storage used: about {size}', args: {'size': _formatPackBytes(usage)})),
            if (info.installedBytes > 0)
              Text(tr(context, 'Extra editions: {size}', args: {'size': _formatPackBytes(info.installedBytes)})),
          ] else ...[
            Text(tr(context, 'Downloaded files: {size}', args: {'size': _formatPackBytes(info.totalBytes)})),
            Text(tr(context, 'Quran pages: {size}', args: {'size': _formatPackBytes(info.installedBytes)})),
            Text(tr(context, 'Temporary ZIP cache: {size}', args: {'size': _formatPackBytes(info.archiveBytes)})),
            if (info.archiveBytes > 0) OutlinedButton.icon(
              icon: const Icon(Icons.cleaning_services_outlined), label: Text(tr(context, 'Clear temporary ZIP cache')),
              onPressed: controller.hasActiveOfflinePackDownloads ? null : () async {
                final clear = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
                  title: Text(tr(dialog, 'Clear temporary ZIP cache?')),
                  content: Text(tr(dialog, 'Only completed ZIP archives will be removed. Downloaded Quran pages, notes and progress will stay saved.')),
                  actions: [TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(tr(dialog, 'Cancel'))),
                    FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text(tr(dialog, 'Clear')))],
                ));
                if (clear != true || !context.mounted) return;
                try { await controller.clearOfflineArchiveCache(); } catch (_) {
                  if (context.mounted) { ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(context, 'Unable to clear temporary cache. Please try again.')))); }
                }
              }),
          ],
          if (info != null && info.partialBytes > 0 && !controller.hasActiveOfflinePackDownloads)
            Text(tr(context, 'Paused data: {size}', args: {'size': _formatPackBytes(info.partialBytes)})),
          Text(tr(context, free == null ? tr(context, 'Available space could not be measured.') :
            tr(context, controller.availableStorageBytes == null ? 'Browser storage available: about {size}' : 'Device space available: {size}',
              args: {'size': _formatPackBytes(free.toInt())}))),
          if (quota != null) Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(tr(context, 'Browser storage is an estimate and may be cleared by the browser.'), style: theme.textTheme.bodySmall),
          ),
          const SizedBox(height: 8),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(tr(context, 'Wi-Fi-only downloads')),
            subtitle: Text(tr(context, controller.supportsWifiOnlyDownloads
                ? 'Pause edition downloads when Wi-Fi disconnects.'
                : 'Wi-Fi detection is available in the mobile app.')),
            value: controller.wifiOnlyDownloads,
            onChanged: ReaderAnalyticsService.instance.change('quran_asset_packs_screen.supports_wifi_only_downloads', !controller.supportsWifiOnlyDownloads ? null : (value) async {
              try {
                await controller.setWifiOnlyDownloads(value);
              } catch (_) {
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(tr(context, 'Unable to save download setting.'))),
                );
              }
            }),
          ),
        ]),
      ),
    );
  }
}
