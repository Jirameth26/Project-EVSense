import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/widgets/responsive_scaffold.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      appBar: AppBar(title: const Text('ประวัติทริปและส่งออก ZIP')),
      body: const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'รายการประวัติทริป แถบความคืบหน้า X/60 ทริป และปุ่มแชร์ไฟล์ .zip '
            'จะพัฒนาใน Phase 3',
          ),
        ),
      ),
    );
  }
}
