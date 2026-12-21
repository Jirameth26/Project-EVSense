import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/widgets/responsive_scaffold.dart';

class RecordingHudScreen extends StatelessWidget {
  const RecordingHudScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      appBar: AppBar(title: const Text('กำลังบันทึกทริป (HUD)')),
      body: const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'ระบบบันทึกพิกัด GPS + UserAccelerometer (1 Hz) ผ่าน Foreground Service '
            'และหน้าจอ Minimal Car HUD จะพัฒนาใน Phase 1–2',
          ),
        ),
      ),
    );
  }
}
