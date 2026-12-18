import 'package:material_ui/material_ui.dart';
import 'package:xr_kit/xr_kit.dart';

import 'xr_demo.dart';

/// Hardware checklist screen from the plan (section 2).
///
/// Holds a counter, a text field, a long list and a focus indicator so a
/// tester can confirm that state, scroll position and input survive space
/// transitions and panel resizing.
class PanelLab extends StatefulWidget {
  const PanelLab({super.key, required this.demo});

  final XrDemo demo;

  @override
  State<PanelLab> createState() => _PanelLabState();
}

class _PanelLabState extends State<PanelLab> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final _fieldFocus = FocusNode(debugLabel: 'field');
  final _counterFocus = FocusNode(debugLabel: 'counter');
  int _counter = 0;

  @override
  void initState() {
    super.initState();
    for (final node in [_fieldFocus, _counterFocus]) {
      node.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    _fieldFocus.dispose();
    _counterFocus.dispose();
    super.dispose();
  }

  String get _focusLabel {
    if (_fieldFocus.hasFocus) return 'text field';
    if (_counterFocus.hasFocus) return 'counter';
    return 'none';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListenableBuilder(
            listenable: widget.demo,
            builder: (context, _) => _SpaceControls(demo: widget.demo),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Count: $_counter',
                  key: const Key('count'),
                  style: theme.textTheme.headlineSmall,
                ),
              ),
              FilledButton(
                key: const Key('increment'),
                focusNode: _counterFocus,
                onPressed: () => setState(() => _counter++),
                child: const Text('+1'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('field'),
            controller: _text,
            focusNode: _fieldFocus,
            decoration: const InputDecoration(
              labelText: 'Type something',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Text('Focus: $_focusLabel', key: const Key('focus')),
          const SizedBox(height: 8),
          Expanded(
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: ListView.builder(
                key: const Key('list'),
                controller: _scroll,
                itemCount: 100,
                itemBuilder: (context, i) =>
                    ListTile(dense: true, title: Text('Row ${i + 1}')),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SpaceControls extends StatelessWidget {
  const _SpaceControls({required this.demo});

  final XrDemo demo;

  @override
  Widget build(BuildContext context) {
    final caps = demo.capabilities;
    final canToggle =
        caps != null && (caps.canRequestFullSpace || caps.canRequestHomeSpace);
    final mode = switch (caps?.spaceMode) {
      null => '…',
      XrSpaceMode.unavailable => 'Not an XR device',
      XrSpaceMode.unknown => 'XR session not running',
      XrSpaceMode.home => 'Home Space',
      XrSpaceMode.full => 'Full Space',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(mode, key: const Key('mode'))),
            Text(
              'Transitions: ${demo.transitions}',
              key: const Key('transitions'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        FilledButton.tonal(
          key: const Key('toggleSpace'),
          onPressed: canToggle && !demo.busy ? demo.toggleSpace : null,
          child: Text(switch (caps) {
            null => 'Checking…',
            _ when caps.canRequestFullSpace => 'Enter Full Space',
            _ when caps.canRequestHomeSpace => 'Return to Home Space',
            _ => 'Space switching unavailable',
          }),
        ),
        if (demo.lastError != null) ...[
          const SizedBox(height: 8),
          Text(
            demo.lastError!,
            key: const Key('labError'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
      ],
    );
  }
}
