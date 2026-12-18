import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:xr_kit/xr_kit.dart';
import 'package:xr_kit/xr_kit_platform_interface.dart';

import 'jarvis_card.dart';
import 'jarvis_card_controller.dart';

void main() {
  runApp(const JarvisMockApp());
}

/// Mock Jarvis card (plan section 6): the first consumer of xr_kit.
///
/// Built only from xr_kit's public API and the README's install steps. On
/// the XREAL Aura the card can move into Full Space; on a phone it is an
/// ordinary screen.
class JarvisMockApp extends StatefulWidget {
  const JarvisMockApp({super.key, this.platform, this.card});

  /// Injected in tests (`FakeXrKitPlatform`); defaults to the real host.
  final XrKitPlatform? platform;

  /// Injected in tests to control streaming speed.
  final JarvisCardController? card;

  @override
  State<JarvisMockApp> createState() => _JarvisMockAppState();
}

class _JarvisMockAppState extends State<JarvisMockApp> {
  late final XrKit _xr = XrKit(platform: widget.platform);
  late final JarvisCardController _card = widget.card ?? JarvisCardController();
  StreamSubscription<XrCapabilities>? _changes;
  XrCapabilities? _caps;
  String? _error;

  @override
  void initState() {
    super.initState();
    _changes = _xr.capabilityChanges.listen(_onCaps);
    _xr.capabilities().then(_onCaps, onError: _onError);
  }

  @override
  void dispose() {
    _changes?.cancel();
    _xr.dispose();
    if (widget.card == null) _card.dispose();
    super.dispose();
  }

  void _onCaps(XrCapabilities caps) {
    if (mounted) setState(() => _caps = caps);
  }

  void _onError(Object e) {
    if (mounted) setState(() => _error = '$e');
  }

  Future<void> _toggleSpace() async {
    final caps = _caps;
    if (caps == null) return;
    setState(() => _error = null);
    try {
      if (caps.canRequestFullSpace) {
        await _xr.requestFullSpace();
      } else if (caps.canRequestHomeSpace) {
        await _xr.requestHomeSpace();
      }
    } on XrException catch (e) {
      _onError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final caps = _caps;
    final canToggle =
        caps != null && (caps.canRequestFullSpace || caps.canRequestHomeSpace);
    return MaterialApp(
      title: 'Jarvis (mock)',
      theme: ThemeData(colorSchemeSeed: Colors.deepPurple),
      home: Scaffold(
        appBar: AppBar(
          title: const Text('Jarvis (mock)'),
          actions: [
            if (canToggle)
              TextButton.icon(
                key: const Key('space'),
                onPressed: _toggleSpace,
                icon: Icon(
                  caps.canRequestFullSpace
                      ? Icons.open_in_full
                      : Icons.close_fullscreen,
                ),
                label: Text(
                  caps.canRequestFullSpace ? 'Full Space' : 'Home Space',
                ),
              ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: ListenableBuilder(
                  listenable: _card,
                  builder: (context, _) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_card.isVisible)
                        JarvisCard(controller: _card)
                      else
                        FilledButton.icon(
                          key: const Key('showCard'),
                          onPressed: _card.show,
                          icon: const Icon(Icons.auto_awesome),
                          label: const Text('Show Jarvis'),
                        ),
                      const SizedBox(height: 16),
                      Text(
                        _describe(caps),
                        key: const Key('xrStatus'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (_error != null)
                        Text(
                          _error!,
                          key: const Key('xrError'),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _describe(XrCapabilities? caps) {
    if (caps == null) return 'Checking XR support…';
    if (!caps.isXrDevice) return 'Not an XR device: shown as a normal screen';
    return switch (caps.spaceMode) {
      XrSpaceMode.full => 'Full Space',
      XrSpaceMode.home => 'Home Space',
      _ => 'XR session not running',
    };
  }
}
