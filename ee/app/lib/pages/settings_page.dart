import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../services/netplane_service.dart';
import '../services/theme_store.dart';
import 'login_page.dart';

const _themeOptions = [
  (mode: ThemeMode.system, label: 'System', icon: LucideIcons.monitor),
  (mode: ThemeMode.light, label: 'Light', icon: LucideIcons.sun),
  (mode: ThemeMode.dark, label: 'Dark', icon: LucideIcons.moon),
];

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);

    return Scaffold(
      backgroundColor: theme.colorScheme.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  ShadButton.ghost(
                    padding: EdgeInsets.zero,
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Icon(LucideIcons.arrowLeft),
                  ),
                  const SizedBox(width: 8),
                  Text('Settings', style: theme.textTheme.h3),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  Text('Appearance', style: theme.textTheme.large),
                  const SizedBox(height: 4),
                  Text(
                    'Choose how Netplane looks.',
                    style: theme.textTheme.muted,
                  ),
                  const SizedBox(height: 12),
                  ValueListenableBuilder<ThemeMode>(
                    valueListenable: ThemeStore.instance.themeMode,
                    builder: (context, currentMode, _) {
                      return Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.muted,
                          borderRadius: theme.radius,
                          border: Border.all(color: theme.colorScheme.border),
                        ),
                        child: Row(
                          children: _themeOptions.map((option) {
                            final selected = currentMode == option.mode;
                            void onPressed() => unawaited(
                              ThemeStore.instance.setThemeMode(option.mode),
                            );
                            final label = Flexible(
                              child: Text(
                                option.label,
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                            final icon = Icon(option.icon, size: 16);
                            const padding = EdgeInsets.symmetric(horizontal: 8);

                            return Expanded(
                              child: selected
                                  ? ShadButton(
                                      height: 36,
                                      gap: 6,
                                      padding: padding,
                                      onPressed: onPressed,
                                      leading: icon,
                                      child: label,
                                    )
                                  : ShadButton.ghost(
                                      height: 36,
                                      gap: 6,
                                      padding: padding,
                                      onPressed: onPressed,
                                      leading: icon,
                                      child: label,
                                    ),
                            );
                          }).toList(),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: ShadButton.destructive(
                  onPressed: () async {
                    await NetplaneService.instance.stop();
                    if (!context.mounted) return;
                    Navigator.of(context).pushAndRemoveUntil(
                      MaterialPageRoute(builder: (_) => const LoginPage()),
                      (route) => false,
                    );
                  },
                  child: const Text('Disconnect'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
