import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:evsense/core/database/database_providers.dart';
import 'package:evsense/core/database/models/driver.dart';
import 'package:evsense/core/database/models/trip.dart';
import 'package:evsense/core/database/models/vehicle.dart';
import 'package:evsense/core/database/repositories/trip_repository.dart';
import 'package:evsense/core/utils/dashboard_photo_service.dart';
import 'package:evsense/features/trip_logger/presentation/home_pre_trip_screen.dart';

class TripHistoryState {
  const TripHistoryState({
    this.allTrips = const [],
    this.driversById = const {},
    this.vehiclesById = const {},
    this.activeFilter = TripHistoryFilter.all,
    this.isLoading = true,
    this.errorMessage,
    this.isSelectionMode = false,
    this.selectedTripIds = const {},
  });

  final List<Trip> allTrips;
  final Map<String, Driver> driversById;
  final Map<String, Vehicle> vehiclesById;
  final TripHistoryFilter activeFilter;
  final bool isLoading;
  final String? errorMessage;
  final bool isSelectionMode;
  final Set<String> selectedTripIds;

  List<Trip> get filteredTrips => switch (activeFilter) {
        TripHistoryFilter.all => allTrips,
        TripHistoryFilter.unexported => allTrips
            .where((t) => t.status == 'COMPLETED' && !t.isExported)
            .toList(),
        TripHistoryFilter.valid => allTrips
            .where((t) => t.status == 'COMPLETED' && t.isValidQuality)
            .toList(),
      };

  List<Trip> get unexportedTrips => allTrips
      .where((t) => t.status == 'COMPLETED' && !t.isExported)
      .toList();

  int get validTripCount => allTrips
      .where((t) => t.status == 'COMPLETED' && t.isValidQuality)
      .length;

  int get completedTripCount =>
      allTrips.where((t) => t.status == 'COMPLETED').length;

  List<Trip> get selectedTrips => allTrips
      .where((t) => t.status == 'COMPLETED' && selectedTripIds.contains(t.tripId))
      .toList();

  String driverLabelFor(String driverId) =>
      driversById[driverId]?.uiLabel ?? driverId;

  String vehicleLabelFor(String vehicleId) =>
      vehiclesById[vehicleId]?.displayLabel ?? vehicleId;

  TripHistoryState copyWith({
    List<Trip>? allTrips,
    Map<String, Driver>? driversById,
    Map<String, Vehicle>? vehiclesById,
    TripHistoryFilter? activeFilter,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
    bool? isSelectionMode,
    Set<String>? selectedTripIds,
  }) {
    return TripHistoryState(
      allTrips: allTrips ?? this.allTrips,
      driversById: driversById ?? this.driversById,
      vehiclesById: vehiclesById ?? this.vehiclesById,
      activeFilter: activeFilter ?? this.activeFilter,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      isSelectionMode: isSelectionMode ?? this.isSelectionMode,
      selectedTripIds: selectedTripIds ?? this.selectedTripIds,
    );
  }
}

final tripHistoryProvider =
    NotifierProvider<TripHistoryNotifier, TripHistoryState>(
  TripHistoryNotifier.new,
);

class TripHistoryNotifier extends Notifier<TripHistoryState> {
  @override
  TripHistoryState build() => const TripHistoryState();

  Future<void> load() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final tripRepo = ref.read(tripRepositoryProvider);
      final driverRepo = ref.read(driverRepositoryProvider);
      final vehicleRepo = ref.read(vehicleRepositoryProvider);

      final trips = await tripRepo.getHistoryTrips(
        filter: TripHistoryFilter.all,
      );
      final drivers = await driverRepo.getAll();
      final vehicles = await vehicleRepo.getAll();

      final validIds = trips.map((t) => t.tripId).toSet();
      final prunedSelection = state.selectedTripIds.intersection(validIds);

      state = state.copyWith(
        allTrips: trips,
        driversById: {for (final d in drivers) d.driverId: d},
        vehiclesById: {for (final v in vehicles) v.vehicleId: v},
        isLoading: false,
        selectedTripIds: prunedSelection,
        isSelectionMode: prunedSelection.isEmpty ? false : state.isSelectionMode,
      );
    } catch (error) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'ไม่สามารถโหลดประวัติทริปได้: $error',
      );
    }
  }

  void setFilter(TripHistoryFilter filter) {
    if (state.activeFilter == filter) return;
    state = state.copyWith(activeFilter: filter);
  }

  bool _isSelectableTripId(String tripId) {
    for (final trip in state.allTrips) {
      if (trip.tripId == tripId) {
        return trip.status == 'COMPLETED';
      }
    }
    return false;
  }

  void enterSelectionMode({String? initialTripId}) {
    final canSelectInitial =
        initialTripId != null && _isSelectableTripId(initialTripId);
    final nextSelected = <String>{
      ...state.selectedTripIds,
      if (canSelectInitial) initialTripId,
    };
    state = state.copyWith(
      isSelectionMode: true,
      selectedTripIds: nextSelected,
    );
  }

  void exitSelectionMode() {
    state = state.copyWith(
      isSelectionMode: false,
      selectedTripIds: const {},
    );
  }

  void toggleSelect(String tripId) {
    if (!_isSelectableTripId(tripId)) return;
    final next = Set<String>.from(state.selectedTripIds);
    if (next.contains(tripId)) {
      next.remove(tripId);
    } else {
      next.add(tripId);
    }
    state = state.copyWith(
      isSelectionMode: true,
      selectedTripIds: next,
    );
  }

  void selectAllVisible() {
    final visibleIds = state.filteredTrips
        .where((t) => t.status == 'COMPLETED')
        .map((t) => t.tripId)
        .toSet();
    state = state.copyWith(
      isSelectionMode: true,
      selectedTripIds: visibleIds,
    );
  }

  void clearSelection() {
    state = state.copyWith(selectedTripIds: const {});
  }

  /// Deletes a trip from SQLite (including cascaded telemetry) and removes
  /// both start/end dashboard photo files from disk.
  Future<void> deleteTripWithPhotos(Trip trip) async {
    final tripRepo = ref.read(tripRepositoryProvider);
    final photoService = ref.read(dashboardPhotoServiceProvider);

    final deletedPhotos = await tripRepo.deleteTrip(trip.tripId);
    await photoService.deletePhoto(deletedPhotos.startPhotoPath);
    await photoService.deletePhoto(deletedPhotos.endPhotoPath);

    final nextTrips =
        state.allTrips.where((t) => t.tripId != trip.tripId).toList();
    final nextSelected = Set<String>.from(state.selectedTripIds)
      ..remove(trip.tripId);

    state = state.copyWith(
      allTrips: nextTrips,
      selectedTripIds: nextSelected,
      isSelectionMode: nextSelected.isEmpty ? false : state.isSelectionMode,
    );

    ref.invalidate(latestOdometerProvider(trip.vehicleId));
  }
}
