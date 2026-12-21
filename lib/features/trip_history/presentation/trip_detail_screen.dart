import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/widgets/responsive_scaffold.dart';

class TripDetailScreen extends StatelessWidget {
  const TripDetailScreen({super.key, required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      appBar: AppBar(title: const Text('รายละเอียดทริป')),
      body: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'หน้ารายละเอียดและแก้ไขค่าหน้าปัดย้อนหลังของทริป $tripId จะพัฒนาใน Phase 3',
          ),
        ),
      ),
    );
  }
}
