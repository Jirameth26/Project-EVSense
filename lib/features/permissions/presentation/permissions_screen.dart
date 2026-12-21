import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/widgets/responsive_scaffold.dart';

class PermissionsScreen extends StatelessWidget {
  const PermissionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      appBar: AppBar(title: const Text('ตรวจสิทธิ์ระบบและแบตเตอรี่')),
      body: const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'หน้าจอตรวจสิทธิ์แบบ 2 ขั้นตอน (Fine -> Background Location), '
            'Notifications และคู่มือปลดล็อกแบตเตอรี่แยกตามยี่ห้อ Android '
            'จะพัฒนาใน Phase 2',
          ),
        ),
      ),
    );
  }
}
