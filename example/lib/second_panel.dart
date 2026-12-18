import 'package:material_ui/material_ui.dart';

/// Library holding the second panel's entrypoint, passed to
/// `XrKit.openExperimentalPanel` as `libraryUri`.
const String secondPanelLibrary = 'package:xr_kit_example/second_panel.dart';

/// Name of the entrypoint below.
const String secondPanelEntrypoint = 'secondPanelMain';

/// Entrypoint for the experimental second panel, run in its own engine.
@pragma('vm:entry-point')
void secondPanelMain() => runApp(const SecondPanelApp());

/// UI for the experimental second panel (plan row 06).
///
/// Runs in its own Flutter engine, so its counter and text are independent
/// of Panel Lab. Use it to check separate state and keyboard focus between
/// the two panels.
class SecondPanelApp extends StatelessWidget {
  const SecondPanelApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Second panel',
      theme: ThemeData(colorSchemeSeed: Colors.teal),
      home: const _SecondPanel(),
    );
  }
}

class _SecondPanel extends StatefulWidget {
  const _SecondPanel();

  @override
  State<_SecondPanel> createState() => _SecondPanelState();
}

class _SecondPanelState extends State<_SecondPanel> {
  final _focus = FocusNode();
  int _count = 0;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Second panel (experimental)')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Separate engine and state. Its count should not change '
              'Panel Lab, and typing here should not move focus there.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Text(
                  '$_count',
                  key: const Key('secondCount'),
                  style: theme.textTheme.displaySmall,
                ),
                const SizedBox(width: 24),
                FilledButton.icon(
                  key: const Key('secondIncrement'),
                  onPressed: () => setState(() => _count++),
                  icon: const Icon(Icons.add),
                  label: const Text('Increment'),
                ),
              ],
            ),
            const SizedBox(height: 24),
            TextField(
              key: const Key('secondField'),
              focusNode: _focus,
              decoration: const InputDecoration(
                labelText: 'Type here',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _focus.hasFocus ? 'Field has focus' : 'Field not focused',
              key: const Key('secondFocus'),
            ),
          ],
        ),
      ),
    );
  }
}
