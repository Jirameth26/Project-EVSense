import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:evsense/app.dart';
import 'package:evsense/core/constants/default_vehicle.dart';

void main() {
  test('Default seed data matches OMODA C5 EV 2026 MAX+ spec', () {
    const vehicle = DefaultSeedData.omodaC5Ev2026MaxPlus;
    expect(vehicle.vehicleId, 'omoda_c5_ev_2026_max_plus');
    expect(vehicle.brand, 'OMODA');
    expect(vehicle.model, 'C5 EV MAX+');
    expect(vehicle.modelYear, 2026);
    expect(vehicle.batteryType, 'LFP');
    expect(vehicle.batteryKwh, 50.6);
    expect(vehicle.motorHp, 211);
    expect(vehicle.ratedRangeKm, 422.0);
    expect(vehicle.rangeStandard, 'NEDC');
    expect(vehicle.dcMaxKw, 110.0);
    expect(vehicle.curbWeightKg, isNull);
  });

  testWidgets('EvSenseApp renders Phase 2 Pre-Trip shell without overflow', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: EvSenseApp()));
    expect(find.text('EVSense Logger'), findsOneWidget);
    expect(find.text('ข้อมูลหน้าปัดก่อนออกเดินทาง'), findsOneWidget);
  });
}
