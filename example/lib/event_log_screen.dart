import 'package:material_ui/material_ui.dart';

import 'xr_demo.dart';

/// Everything the host pushed through `capabilityChanges`, every request
/// result, and every automated check, newest first.
class EventLogScreen extends StatelessWidget {
  const EventLogScreen({super.key, required this.demo});

  final XrDemo demo;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: demo,
      builder: (context, _) {
        final events = demo.events;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${events.length} events',
                      key: const Key('eventCount'),
                    ),
                  ),
                  TextButton(
                    key: const Key('clearLog'),
                    onPressed: events.isEmpty ? null : demo.clearLog,
                    child: const Text('Clear'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: events.isEmpty
                  ? const Center(child: Text('No events yet'))
                  : ListView.separated(
                      key: const Key('eventList'),
                      itemCount: events.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, i) => _EventTile(events[i]),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _EventTile extends StatelessWidget {
  const _EventTile(this.event);

  final XrEvent event;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, color) = switch (event.kind) {
      XrEventKind.change => (Icons.sync_alt, scheme.primary),
      XrEventKind.request => (Icons.send, scheme.secondary),
      XrEventKind.error => (Icons.error_outline, scheme.error),
      XrEventKind.test => (Icons.check_circle_outline, scheme.tertiary),
    };
    final t = event.time;
    String two(int n) => n.toString().padLeft(2, '0');
    return ListTile(
      dense: true,
      leading: Icon(icon, color: color),
      title: Text(event.message),
      subtitle: Text(
        '${event.kind.name} · ${two(t.hour)}:${two(t.minute)}:${two(t.second)}',
      ),
    );
  }
}
