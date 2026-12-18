import 'package:material_ui/material_ui.dart';

import 'jarvis_card_controller.dart';

/// The mock Jarvis card: status, streamed answer, microphone and dismiss.
class JarvisCard extends StatelessWidget {
  const JarvisCard({super.key, required this.controller});

  final JarvisCardController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final phase = controller.phase;
        final listening = phase == JarvisPhase.listening;
        return Card(
          elevation: 4,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 12, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.auto_awesome, color: theme.colorScheme.primary),
                    const SizedBox(width: 12),
                    Text('Jarvis', style: theme.textTheme.titleLarge),
                    const Spacer(),
                    IconButton(
                      key: const Key('dismiss'),
                      tooltip: 'Dismiss',
                      onPressed: controller.dismiss,
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _status(phase),
                  key: const Key('status'),
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 96),
                  child: Text(
                    controller.text.isEmpty && phase == JarvisPhase.idle
                        ? 'Tap the microphone and ask something.'
                        : controller.text,
                    key: const Key('answer'),
                    style: theme.textTheme.bodyLarge,
                  ),
                ),
                const SizedBox(height: 16),
                Center(
                  child: FloatingActionButton.large(
                    key: const Key('mic'),
                    heroTag: null,
                    tooltip: listening ? 'Stop and answer' : 'Ask Jarvis',
                    backgroundColor: listening
                        ? theme.colorScheme.error
                        : theme.colorScheme.primaryContainer,
                    foregroundColor: listening
                        ? theme.colorScheme.onError
                        : theme.colorScheme.onPrimaryContainer,
                    onPressed: controller.onMicPressed,
                    child: Icon(listening ? Icons.stop : Icons.mic),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  static String _status(JarvisPhase phase) => switch (phase) {
    JarvisPhase.idle => 'Ready',
    JarvisPhase.listening => 'Listening… tap again to finish',
    JarvisPhase.responding => 'Answering',
    JarvisPhase.done => 'Done. Tap the microphone to ask again',
    JarvisPhase.dismissed => '',
  };
}
