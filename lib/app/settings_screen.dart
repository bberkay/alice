import 'package:material_ui/material_ui.dart';

import '../sync/sync_panel.dart';
import '../sync/syncer.dart';
import 'settings.dart';
import 'theme.dart';

/// The one page of settings, behind the gear in the library: whether the
/// app is light or dark or as the device is, and everything about syncing.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.settings, required this.syncer});

  final Settings settings;
  final Syncer syncer;

  @override
  Widget build(BuildContext context) {
    final colors = LeafColors.of(context);
    return SystemBars(
      color: colors.background,
      child: Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 52,
                child: Row(
                  children: [
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(Icons.arrow_back),
                      tooltip: 'Library',
                      color: colors.text,
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 4),
                    Text('Settings', style: interface(15, colors.text, weight: 600)),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const _Heading('Theme'),
                        // The button in a book's bar chooses light or dark
                        // too. Only here can the choice be handed back to
                        // the device.
                        ListenableBuilder(
                          listenable: settings,
                          builder: (context, child) => Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final (choice, label) in const [
                                (ThemeChoice.system, 'System'),
                                (ThemeChoice.light, 'Light'),
                                (ThemeChoice.dark, 'Dark'),
                              ])
                                LeafChoice(
                                  label: label,
                                  selected: settings.theme == choice,
                                  onPressed: () => settings.theme = choice,
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 32),
                        const _Heading('Syncing'),
                        SyncPanel(syncer: syncer),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(text, style: interface(13, LeafColors.of(context).secondary, weight: 600)),
    );
  }
}
