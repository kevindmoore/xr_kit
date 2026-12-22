import 'package:material_ui/material_ui.dart';
import 'package:xr_kit/xr_kit.dart';

import 'draw_order.dart';
import 'xr_demo.dart';

/// Every field of [XrCapabilities], both space requests, and the
/// automated checks from the plan's hardware checklist.
class DiagnosticsScreen extends StatelessWidget {
  const DiagnosticsScreen({super.key, required this.demo});

  final XrDemo demo;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: demo,
      builder: (context, _) {
        final caps = demo.capabilities;
        if (caps == null) {
          return const Center(child: CircularProgressIndicator());
        }
        return RefreshIndicator(
          onRefresh: demo.refresh,
          child: ListView(
            key: const Key('diagnosticsList'),
            padding: const EdgeInsets.all(16),
            children: [
              _ModeBanner(caps: caps),
              const SizedBox(height: 8),
              _Section(
                title: 'Device',
                rows: {
                  'Model': caps.deviceModel.isEmpty ? '—' : caps.deviceModel,
                  'Android SDK': caps.sdkInt == 0 ? '—' : '${caps.sdkInt}',
                  'XR device (isXrDevice)': _yesNo(caps.isXrDevice),
                  'Spatial API': _feature(
                    caps.spatialApiSupported,
                    caps.spatialApiVersion,
                  ),
                  'OpenXR': _feature(caps.openXrSupported, caps.openXrVersion),
                  'Display': switch (demo.displayBlendMode) {
                    null => '—',
                    XrDisplayBlendMode.additive =>
                      'see-through (additive: dark is transparent)',
                    XrDisplayBlendMode.alphaBlend => 'opaque (alpha blend)',
                    XrDisplayBlendMode.noDisplay => 'no XR display',
                    XrDisplayBlendMode.unknown => 'unknown',
                  },
                },
              ),
              _Section(
                title: 'Current state',
                rows: {
                  'Activity attached': _yesNo(caps.activityAttached),
                  'Space mode': caps.spaceMode.name,
                  'XR session': caps.sessionMessage ?? 'ok',
                  'Transitions observed': '${demo.transitions}',
                },
              ),
              _Section(
                title: 'Allowed now',
                rows: {
                  'Can request Full Space': _yesNo(caps.canRequestFullSpace),
                  'Can request Home Space': _yesNo(caps.canRequestHomeSpace),
                },
              ),
              const SizedBox(height: 8),
              Text(
                'Requests are sent even when not allowed, so the typed '
                'error is visible.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  FilledButton(
                    key: const Key('requestFull'),
                    onPressed: demo.busy ? null : demo.requestFullSpace,
                    child: const Text('Request Full Space'),
                  ),
                  OutlinedButton(
                    key: const Key('requestHome'),
                    onPressed: demo.busy ? null : demo.requestHomeSpace,
                    child: const Text('Request Home Space'),
                  ),
                  TextButton.icon(
                    key: const Key('refresh'),
                    onPressed: demo.refresh,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Query again'),
                  ),
                ],
              ),
              if (demo.lastError != null) ...[
                const SizedBox(height: 8),
                Text(
                  demo.lastError!,
                  key: const Key('lastError'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const Divider(height: 32),
              Text(
                'Automated checks',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  FilledButton.tonal(
                    key: const Key('roundTrips'),
                    onPressed: demo.busy ? null : demo.runRoundTrips,
                    child: const Text('10 space round trips'),
                  ),
                  FilledButton.tonal(
                    key: const Key('lifecycle'),
                    onPressed: demo.busy ? null : demo.runLifecycleCheck,
                    child: const Text('Controller lifecycle'),
                  ),
                ],
              ),
              if (demo.testStatus != null) ...[
                const SizedBox(height: 8),
                Text(demo.testStatus!, key: const Key('testStatus')),
              ],
              const Divider(height: 32),
              Text(
                'Second panel (experimental)',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                'Full Space only. Each panel runs its own Flutter engine. '
                'The side panel and toolbar have separate ids, so both can '
                'be open at once. Try both render modes. Move a panel by its '
                'bar, close it and reopen it: it comes back where you left it.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              SwitchListTile(
                key: const Key('autoOpenPanel'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Open it when entering Full Space'),
                value: demo.autoOpenPanel,
                onChanged: (v) => demo.autoOpenPanel = v,
              ),
              SwitchListTile(
                key: const Key('panelStaysPut'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Side panel stays put'),
                subtitle: const Text(
                  "Doesn't follow when you move the main panel.",
                ),
                value: demo.panelStaysPut,
                onChanged: (v) => demo.panelStaysPut = v,
              ),
              SwitchListTile(
                key: const Key('pinToSurfaces'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Side panel sticks to walls and tables'),
                subtitle: const Text(
                  'Drag it near a surface to pin it. Needs scene '
                  'understanding (Tracking tab).',
                ),
                value: demo.pinToSurfaces,
                onChanged: (v) => demo.pinToSurfaces = v,
              ),
              SegmentedButton<XrPanelPlacement>(
                key: const Key('panelPlacement'),
                segments: [
                  for (final p in XrPanelPlacement.values)
                    ButtonSegment(value: p, label: Text(p.name)),
                ],
                selected: {demo.placement},
                onSelectionChanged: (s) => demo.placement = s.first,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  FilledButton.tonal(
                    key: const Key('openToolbar'),
                    onPressed: demo.busy ? null : demo.openToolbar,
                    child: const Text('Toolbar below'),
                  ),
                  FilledButton.tonal(
                    key: const Key('openPanelSurface'),
                    onPressed: demo.busy
                        ? null
                        : () => demo.openPanel(XrPanelRenderMode.surface),
                    child: const Text('Open (surface)'),
                  ),
                  FilledButton.tonal(
                    key: const Key('openPanelTexture'),
                    onPressed: demo.busy
                        ? null
                        : () => demo.openPanel(XrPanelRenderMode.texture),
                    child: const Text('Open (texture)'),
                  ),
                  OutlinedButton(
                    key: const Key('closePanel'),
                    onPressed: demo.busy || demo.panel == null
                        ? null
                        : demo.closePanel,
                    child: const Text('Close side'),
                  ),
                  OutlinedButton(
                    key: const Key('closeToolbar'),
                    onPressed: demo.busy || demo.toolbar == null
                        ? null
                        : demo.closeToolbar,
                    child: const Text('Close toolbar'),
                  ),
                  OutlinedButton(
                    key: const Key('forgetPanelPositions'),
                    onPressed: demo.busy ? null : demo.forgetPanelPositions,
                    child: const Text('Forget positions'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                demo.panels.isEmpty
                    ? 'No extra panels open'
                    : [
                        for (final p in demo.panels.values)
                          'Open: ${p.id}, ${p.renderMode.name}, '
                              '${p.placement.name}, first frame in '
                              '${p.startup.inMilliseconds} ms',
                      ].join('\n'),
                key: const Key('panelStatus'),
              ),
              DrawOrderCard(test: demo.drawOrder),
            ],
          ),
        );
      },
    );
  }

  static String _yesNo(bool value) => value ? 'yes' : 'no';

  static String _feature(bool supported, int version) =>
      supported ? 'yes (version $version)' : 'no';
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.rows});

  final String title;
  final Map<String, String> rows;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          for (final MapEntry(:key, :value) in rows.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Text(key)),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      value,
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ModeBanner extends StatelessWidget {
  const _ModeBanner({required this.caps});

  final XrCapabilities caps;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (text, color) = caps.isXrDevice
        ? ('Android XR device', scheme.primaryContainer)
        : (
            'Not an XR device. Showing the standard screen.',
            scheme.surfaceContainerHighest,
          );
    return Card(
      color: color,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(text, key: const Key('modeBanner')),
      ),
    );
  }
}
