import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/widgets/responsive_scaffold.dart';

class EndTripScreen extends StatelessWidget {
  const EndTripScreen({super.key, required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      appBar: AppBar(title: const Text('ปิดทริปและบันทึกค่าหน้าปัด')),
      body: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'ฟอร์มปิดทริปและ 1-Tap Context Chips สำหรับทริป $tripId จะพัฒนาใน Phase 2',
          ),
        ),
      ),
    );
  }
}
