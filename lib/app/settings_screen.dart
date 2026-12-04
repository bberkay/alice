import 'package:material_ui/material_ui.dart';

import '../sync/sync_panel.dart';
import '../sync/syncer.dart';
import 'settings.dart';
import 'theme.dart';
import 'version.dart';

/// The one page of settings, behind the gear in the library: whether the
/// app is light or dark or as the device is, and everything about syncing.
/// Each group of things stands on a card of its own.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.settings, required this.syncer});

  final Settings settings;
  final Syncer syncer;

  @override
  Widget build(BuildContext context) {
    final colors = LeafColors.of(context);
    final top = MediaQuery.paddingOf(context).top;
    return SystemBars(
      color: colors.background,
      darkTop: colors.spread ? true : null,
      child: Scaffold(
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              color: colors.chrome,
              padding: EdgeInsets.only(top: top),
              height: 56 + top,
              child: Row(
                children: [
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.arrow_back),
                    tooltip: 'Library',
                    color: colors.onChrome,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 6),
                  Text('Settings', style: titleStyle(19, colors.onChrome)),
                ],
              ),
            ),
            Expanded(
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 32),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          LeafCard(
                            heading: 'Appearance',
                            children: [
                              // The button in a book's bar chooses light or
                              // dark too. Only here can the choice be handed
                              // back to the device.
                              ListenableBuilder(
                                listenable: settings,
                                builder: (context, child) => LeafSegments<ThemeChoice>(
                                  choices: const [
                                    (ThemeChoice.system, 'System'),
                                    (ThemeChoice.light, 'Light'),
                                    (ThemeChoice.dark, 'Dark'),
                                  ],
                                  chosen: settings.theme,
                                  onChosen: (choice) => settings.theme = choice,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'System follows this device’s own setting.',
                                style: interface(13, colors.secondary, height: 1.4),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          SyncPanel(syncer: syncer),
                          const SizedBox(height: 22),
                          Center(child: Text('Feather $appVersion', style: interface(12.5, colors.secondary))),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
