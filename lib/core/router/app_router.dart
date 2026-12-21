import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:evsense/features/permissions/presentation/permissions_screen.dart';
import 'package:evsense/features/trip_history/presentation/history_screen.dart';
import 'package:evsense/features/trip_history/presentation/trip_detail_screen.dart';
import 'package:evsense/features/trip_logger/presentation/end_trip_screen.dart';
import 'package:evsense/features/trip_logger/presentation/home_pre_trip_screen.dart';
import 'package:evsense/features/trip_logger/presentation/recording_hud_screen.dart';

abstract final class AppRoutes {
  static const String home = '/';
  static const String permissions = '/permissions';
  static const String recording = '/recording';
  static const String endTrip = '/end-trip/:tripId';
  static const String history = '/history';
  static const String tripDetail = '/history/:tripId';
}

final GoRouter appRouter = GoRouter(
  initialLocation: AppRoutes.home,
  routes: [
    GoRoute(
      path: AppRoutes.home,
      name: 'home',
      builder: (BuildContext context, GoRouterState state) =>
          const HomePreTripScreen(),
    ),
    GoRoute(
      path: AppRoutes.permissions,
      name: 'permissions',
      builder: (BuildContext context, GoRouterState state) =>
          const PermissionsScreen(),
    ),
    GoRoute(
      path: AppRoutes.recording,
      name: 'recording',
      builder: (BuildContext context, GoRouterState state) =>
          const RecordingHudScreen(),
    ),
    GoRoute(
      path: AppRoutes.endTrip,
      name: 'endTrip',
      builder: (BuildContext context, GoRouterState state) {
        final tripId = state.pathParameters['tripId'] ?? '';
        return EndTripScreen(tripId: tripId);
      },
    ),
    GoRoute(
      path: AppRoutes.history,
      name: 'history',
      builder: (BuildContext context, GoRouterState state) =>
          const HistoryScreen(),
    ),
    GoRoute(
      path: AppRoutes.tripDetail,
      name: 'tripDetail',
      builder: (BuildContext context, GoRouterState state) {
        final tripId = state.pathParameters['tripId'] ?? '';
        return TripDetailScreen(tripId: tripId);
      },
    ),
  ],
);
