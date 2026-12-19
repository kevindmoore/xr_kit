import 'package:material_ui/material_ui.dart';
import 'package:xr_kit/xr_kit.dart';
import 'package:xr_kit/xr_kit_platform_interface.dart';

import 'diagnostics_screen.dart';
import 'event_log_screen.dart';
import 'panel_lab.dart';
import 'tracking_demo.dart';
import 'tracking_screen.dart';
import 'xr_demo.dart';

void main() {
  runApp(const XrKitExampleApp());
}

/// xr_kit example and hardware test app.
///
/// Tabs are kept alive in an [IndexedStack], so Panel Lab state survives
/// switching tabs as well as space transitions.
class XrKitExampleApp extends StatefulWidget {
  const XrKitExampleApp({super.key, this.platform});

  /// Injected in tests (`FakeXrKitPlatform`); defaults to the real host.
  final XrKitPlatform? platform;

  @override
  State<XrKitExampleApp> createState() => _XrKitExampleAppState();
}

class _XrKitExampleAppState extends State<XrKitExampleApp> {
  late final XrDemo _demo = XrDemo(
    createController: () => XrKit(platform: widget.platform),
  );
  late final TrackingDemo _tracking = TrackingDemo(_demo);
  int _tab = 0;

  @override
  void dispose() {
    _tracking.dispose();
    _demo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const titles = ['Panel Lab', 'Diagnostics', 'Tracking', 'Events'];
    return MaterialApp(
      title: 'xr_kit example',
      theme: ThemeData(colorSchemeSeed: Colors.indigo),
      home: Scaffold(
        appBar: AppBar(title: Text(titles[_tab])),
        body: IndexedStack(
          index: _tab,
          children: [
            PanelLab(demo: _demo),
            DiagnosticsScreen(demo: _demo),
            TrackingScreen(tracking: _tracking),
            EventLogScreen(demo: _demo),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.view_quilt_outlined),
              label: 'Panel Lab',
            ),
            NavigationDestination(
              icon: Icon(Icons.info_outline),
              label: 'Diagnostics',
            ),
            NavigationDestination(
              icon: Icon(Icons.my_location),
              label: 'Tracking',
            ),
            NavigationDestination(icon: Icon(Icons.list_alt), label: 'Events'),
          ],
        ),
      ),
    );
  }
}
