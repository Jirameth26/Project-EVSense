import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/constants/app_colors.dart';
import 'package:evsense/core/constants/breakpoints.dart';
import 'package:evsense/core/database/models/trip.dart';
import 'package:evsense/core/database/repositories/trip_repository.dart';
import 'package:evsense/core/utils/number_format_utils.dart';
import 'package:evsense/core/widgets/responsive_scaffold.dart';
import 'package:evsense/core/widgets/stable_chip_tile.dart';
import 'package:evsense/core/widgets/status_badge.dart';
import 'package:evsense/features/trip_history/application/trip_history_notifier.dart';
import 'package:evsense/features/trip_history/presentation/export_options_sheet.dart';

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  static const int targetValidTrips = 60;

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(tripHistoryProvider.notifier).load());
  }

  Future<void> _exportTrips(List<Trip> trips) async {
    if (trips.isEmpty) return;
    final result = await showExportOptionsSheet(context, trips: trips);
    if (!mounted || result == null) return;

    await ref.read(tripHistoryProvider.notifier).load();
    if (!mounted) return;

    ref.read(tripHistoryProvider.notifier).exitSelectionMode();

    final message = result.wasMarkedExported
        ? 'Exported ${result.tripIds.length} trips'
        : '.zip created (sharing cancelled)';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _confirmDeleteTrip(Trip trip, String driverLabel) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Trip Permanently'),
        content: Text(
          'Delete trip on ${_formatLocalDateTime(trip)} (Driver: $driverLabel)?\n\n'
          'This permanently deletes the trip, all GPS/sensor telemetry, and dashboard photos from this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('confirm_delete_trip_button'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.danger,
              minimumSize: const Size(0, 44),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    await ref.read(tripHistoryProvider.notifier).deleteTripWithPhotos(trip);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Trip and photos deleted')),
    );
  }

  Future<void> _openTripDetail(Trip trip) async {
    await context.push('/history/${trip.tripId}');
    if (!mounted) return;
    await ref.read(tripHistoryProvider.notifier).load();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(tripHistoryProvider);
    final notifier = ref.read(tripHistoryProvider.notifier);
    final visibleTrips = state.filteredTrips;
    final selectableVisibleTrips = visibleTrips
        .where((t) => t.status == 'COMPLETED')
        .toList();
    final unexportedCount = state.unexportedTrips.length;
    final allVisibleSelected =
        selectableVisibleTrips.isNotEmpty &&
        selectableVisibleTrips.every(
          (t) => state.selectedTripIds.contains(t.tripId),
        );

    return ResponsiveScaffold(
      scrollable: false,
      appBar: state.isSelectionMode
          ? AppBar(
              leading: IconButton(
                key: const ValueKey('exit_selection_mode_button'),
                tooltip: 'Cancel selection',
                onPressed: notifier.exitSelectionMode,
                icon: const Icon(Icons.close_rounded),
              ),
              title: Text('${state.selectedTripIds.length} selected'),
              actions: [
                TextButton(
                  key: const ValueKey('select_all_visible_button'),
                  onPressed: allVisibleSelected
                      ? notifier.clearSelection
                      : notifier.selectAllVisible,
                  child: Text(
                    allVisibleSelected ? 'Clear All' : 'Select All',
                  ),
                ),
              ],
            )
          : AppBar(
              title: const Text('Trip History'),
              actions: [
                if (state.completedTripCount > 0)
                  TextButton.icon(
                    key: const ValueKey('enter_selection_mode_button'),
                    onPressed: () => notifier.enterSelectionMode(),
                    icon: const Icon(Icons.checklist_rounded, size: 20),
                    label: const Text('Select'),
                  ),
              ],
            ),
      bottomNavigationBar: state.isSelectionMode
          ? SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  border: Border(top: BorderSide(color: AppColors.border)),
                ),
                child: Row(
                  children: [
                    OutlinedButton(
                      onPressed: notifier.exitSelectionMode,
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        key: const ValueKey('export_selected_trips_button'),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primaryButton,
                          minimumSize: const Size(0, 52),
                        ),
                        onPressed: state.selectedTrips.isEmpty
                            ? null
                            : () => _exportTrips(state.selectedTrips),
                        icon: const Icon(Icons.folder_zip_outlined),
                        label: Text(
                          'Export Selected (${state.selectedTrips.length})',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: notifier.load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            _ProgressSummaryCard(
              validCount: state.validTripCount,
              totalCompleted: state.completedTripCount,
              unexportedCount: unexportedCount,
              lastExportedLabel: _latestExportLabel(state.allTrips),
            ),
            if (!state.isSelectionMode && unexportedCount > 0) ...[
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const ValueKey('quick_export_unexported_button'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primaryButton,
                  minimumSize: const Size(0, 52),
                ),
                onPressed: () => _exportTrips(state.unexportedTrips),
                icon: const Icon(Icons.ios_share_rounded),
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Export Pending Trips ($unexportedCount)',
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: StableChipTile(
                    key: const ValueKey('filter_chip_all'),
                    label: 'All',
                    selected: state.activeFilter == TripHistoryFilter.all,
                    compactHorizontalPadding: true,
                    minHeight: 42,
                    fontSize: 13,
                    onTap: () => notifier.setFilter(TripHistoryFilter.all),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StableChipTile(
                    key: const ValueKey('filter_chip_unexported'),
                    label: 'Pending',
                    selected:
                        state.activeFilter == TripHistoryFilter.unexported,
                    compactHorizontalPadding: true,
                    minHeight: 42,
                    fontSize: 13,
                    onTap: () =>
                        notifier.setFilter(TripHistoryFilter.unexported),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StableChipTile(
                    key: const ValueKey('filter_chip_valid'),
                    label: 'Valid',
                    selected: state.activeFilter == TripHistoryFilter.valid,
                    selectedBg: AppColors.primarySurface,
                    selectedFg: AppColors.primaryButton,
                    selectedBorder: AppColors.primaryButton,
                    compactHorizontalPadding: true,
                    minHeight: 42,
                    fontSize: 13,
                    onTap: () => notifier.setFilter(TripHistoryFilter.valid),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (state.isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (state.errorMessage != null)
              Card(
                color: AppColors.dangerSurface,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    state.errorMessage!,
                    style: const TextStyle(
                      color: AppColors.danger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              )
            else if (visibleTrips.isEmpty)
              _EmptyHistoryCard(
                hasAnyTrips: state.allTrips.isNotEmpty,
                activeFilter: state.activeFilter,
                onResetFilter: () => notifier.setFilter(TripHistoryFilter.all),
              )
            else ...[
              for (var i = 0; i < visibleTrips.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                _TripHistoryCard(
                  trip: visibleTrips[i],
                  driverLabel: state.driverLabelFor(visibleTrips[i].driverId),
                  isSelectionMode: state.isSelectionMode,
                  isSelected: state.selectedTripIds.contains(
                    visibleTrips[i].tripId,
                  ),
                  onTap: () {
                    if (state.isSelectionMode) {
                      if (visibleTrips[i].status == 'COMPLETED') {
                        notifier.toggleSelect(visibleTrips[i].tripId);
                      }
                    } else {
                      _openTripDetail(visibleTrips[i]);
                    }
                  },
                  onLongPress: visibleTrips[i].status == 'COMPLETED'
                      ? () => notifier.enterSelectionMode(
                          initialTripId: visibleTrips[i].tripId,
                        )
                      : null,
                  onDelete: () => _confirmDeleteTrip(
                    visibleTrips[i],
                    state.driverLabelFor(visibleTrips[i].driverId),
                  ),
                ),
              ],
              const SizedBox(height: 20),
            ],
          ],
        ),
      ),
    );
  }
}

class _ProgressSummaryCard extends StatelessWidget {
  const _ProgressSummaryCard({
    required this.validCount,
    required this.totalCompleted,
    required this.unexportedCount,
    this.lastExportedLabel,
  });

  final int validCount;
  final int totalCompleted;
  final int unexportedCount;
  final String? lastExportedLabel;

  @override
  Widget build(BuildContext context) {
    final progress = (validCount / HistoryScreen.targetValidTrips).clamp(
      0.0,
      1.0,
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Collected $validCount / ${HistoryScreen.targetValidTrips} trips (VALID)',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14.5,
                    color: AppColors.textPrimary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                StatusBadge(
                  label: unexportedCount > 0
                      ? '$unexportedCount pending'
                      : 'All exported',
                  tone: unexportedCount > 0
                      ? StatusTone.warning
                      : StatusTone.success,
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 8,
                child: Stack(
                  children: [
                    const Positioned.fill(
                      child: ColoredBox(color: AppColors.border),
                    ),
                    FractionallySizedBox(
                      widthFactor: progress,
                      child: const ColoredBox(color: AppColors.primary),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              lastExportedLabel != null
                  ? '$totalCompleted completed • Last backup: $lastExportedLabel'
                  : '$totalCompleted completed • No backups yet',
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondary,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TripHistoryCard extends StatelessWidget {
  const _TripHistoryCard({
    required this.trip,
    required this.driverLabel,
    required this.isSelectionMode,
    required this.isSelected,
    required this.onTap,
    required this.onLongPress,
    required this.onDelete,
  });

  final Trip trip;
  final String driverLabel;
  final bool isSelectionMode;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final isSelectable = trip.status == 'COMPLETED';
    final distanceText = trip.odoDistanceKm != null
        ? NumberFormatUtils.formatOdo(trip.odoDistanceKm!)
        : (trip.gpsDistanceKm != null
              ? '${NumberFormatUtils.formatCompact(trip.gpsDistanceKm!)} km (GPS)'
              : '—');

    final deltaSoc = trip.deltaSoc;
    final deltaSocText = deltaSoc == null
        ? '—'
        : deltaSoc >= 0
        ? '-${NumberFormatUtils.formatSoc(deltaSoc)}'
        : '+${NumberFormatUtils.formatSoc(deltaSoc.abs())}';

    final kwhText = trip.calcKwh100km != null
        ? '${NumberFormatUtils.formatCompact(trip.calcKwh100km!, maxDecimals: 2)} kWh/100km'
        : '—';

    final pointsText = '${NumberFormat('#,##0').format(trip.pointCount)} pts';
    final hasPhotos =
        (trip.startPhotoPath?.isNotEmpty ?? false) ||
        (trip.endPhotoPath?.isNotEmpty ?? false);

    final accentColor = _accentColorFor(trip);

    return Card(
      clipBehavior: Clip.antiAlias,
      color: isSelected ? AppColors.primarySurface : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppColors.cardRadius),
        side: isSelected
            ? const BorderSide(color: AppColors.primary, width: 1.6)
            : BorderSide.none,
      ),
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 5,
            child: ColoredBox(
              key: ValueKey('trip_accent_${trip.tripId}'),
              color: accentColor,
            ),
          ),
          InkWell(
            key: ValueKey('trip_card_${trip.tripId}'),
            onTap: (isSelectionMode && !isSelectable) ? null : onTap,
            onLongPress: onLongPress,
            child: Opacity(
              opacity: (isSelectionMode && !isSelectable) ? 0.55 : 1.0,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(19, 14, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        if (isSelectionMode && isSelectable) ...[
                          Checkbox(
                            key: ValueKey('trip_checkbox_${trip.tripId}'),
                            value: isSelected,
                            onChanged: (_) => onTap(),
                            activeColor: AppColors.primary,
                            visualDensity: VisualDensity.compact,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _formatLocalDateTime(trip),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                  color: AppColors.textPrimary,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  const Icon(
                                    Icons.person_outline_rounded,
                                    size: 15,
                                    color: AppColors.textSecondary,
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      driverLabel,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ),
                                  if (hasPhotos) ...[
                                    const SizedBox(width: 8),
                                    const Icon(
                                      Icons.photo_camera_outlined,
                                      size: 15,
                                      color: AppColors.textSecondary,
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (!isSelectionMode)
                          IconButton(
                            key: ValueKey('delete_trip_${trip.tripId}'),
                            tooltip: 'Delete trip',
                            onPressed: onDelete,
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              color: AppColors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final isCompact = AppBreakpoints.isCompact(
                          constraints.maxWidth,
                        );
                        if (isCompact) {
                          return Column(
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: _MetricCell(
                                      label: 'Distance',
                                      value: distanceText,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: _MetricCell(
                                      label: 'Battery Used',
                                      value: deltaSocText,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: _MetricCell(
                                      label: 'Consumption',
                                      value: kwhText,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: _MetricCell(
                                      label: 'GPS Points',
                                      value: pointsText,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(
                              child: _MetricCell(
                                label: 'Distance',
                                value: distanceText,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _MetricCell(
                                label: 'Battery Used',
                                value: deltaSocText,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 2,
                              child: _MetricCell(
                                label: 'Consumption',
                                value: kwhText,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _MetricCell(
                                label: 'GPS Points',
                                value: pointsText,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (trip.status == 'ABORTED')
                          const StatusBadge(
                            label: 'ABORTED',
                            tone: StatusTone.danger,
                          )
                        else ...[
                          for (final flag in trip.qualityFlags)
                            StatusBadge(label: flag, tone: _qualityTone(flag)),
                          if (trip.isExported)
                            const StatusBadge(
                              label: 'Exported',
                              tone: StatusTone.success,
                              icon: Icons.check_circle_outline_rounded,
                            )
                          else
                            const StatusBadge(
                              label: 'Pending',
                              tone: StatusTone.neutral,
                            ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricCell extends StatelessWidget {
  const _MetricCell({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyHistoryCard extends StatelessWidget {
  const _EmptyHistoryCard({
    required this.hasAnyTrips,
    required this.activeFilter,
    required this.onResetFilter,
  });

  final bool hasAnyTrips;
  final TripHistoryFilter activeFilter;
  final VoidCallback onResetFilter;

  @override
  Widget build(BuildContext context) {
    final String title;
    final String subtitle;

    if (!hasAnyTrips) {
      title = 'No trips yet';
      subtitle = 'Completed trips will appear here after you finish recording.';
    } else if (activeFilter == TripHistoryFilter.unexported) {
      title = 'All trips exported';
      subtitle = 'There are no pending trips waiting for export.';
    } else {
      title = 'No matching trips';
      subtitle = 'Try changing the filter to view all trips.';
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
        child: Column(
          children: [
            Icon(
              hasAnyTrips
                  ? Icons.filter_list_off_rounded
                  : Icons.directions_car_outlined,
              size: 44,
              color: AppColors.textSecondary,
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if (hasAnyTrips && activeFilter != TripHistoryFilter.all) ...[
              const SizedBox(height: 14),
              OutlinedButton(
                key: const ValueKey('reset_history_filter_button'),
                onPressed: onResetFilter,
                child: const Text('Show All Trips'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Color _accentColorFor(Trip trip) {
  if (trip.status == 'ABORTED') return const Color(0xFFCBD5E1);
  final flags = trip.qualityFlags;
  if (flags.isEmpty || (flags.length == 1 && flags.first == 'VALID')) {
    return AppColors.primary;
  }
  return AppColors.warning;
}

StatusTone _qualityTone(String flag) {
  return switch (flag) {
    'VALID' => StatusTone.success,
    'CHARGED_MID_TRIP' => StatusTone.danger,
    'ODO_GPS_MISMATCH' ||
    'LOW_GPS_POINTS' ||
    'SHORT_TRIP' ||
    'GPS_GAP' => StatusTone.warning,
    _ => StatusTone.neutral,
  };
}

String? _latestExportLabel(List<Trip> trips) {
  DateTime? latestUtc;
  int latestOffsetMin = 420;
  for (final trip in trips) {
    final raw = trip.exportedAtUtc;
    if (raw == null || raw.isEmpty) continue;
    final parsed = DateTime.tryParse(raw)?.toUtc();
    if (parsed == null) continue;
    if (latestUtc == null || parsed.isAfter(latestUtc)) {
      latestUtc = parsed;
      latestOffsetMin = trip.timezoneOffsetMin;
    }
  }
  if (latestUtc == null) return null;
  final local = latestUtc.add(Duration(minutes: latestOffsetMin));
  return DateFormat('dd/MM/yyyy • HH:mm').format(local);
}

String _formatLocalDateTime(Trip trip) {
  final utc = DateTime.tryParse(trip.startTimeUtc)?.toUtc();
  if (utc == null) return trip.startTimeUtc;
  final local = utc.add(Duration(minutes: trip.timezoneOffsetMin));
  return DateFormat('dd/MM/yyyy • HH:mm').format(local);
}
