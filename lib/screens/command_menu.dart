import 'package:flutter/material.dart';

import 'bug_hunter/bug_hunter_screen.dart';
import 'project_center/project_center_screen.dart';
import 'settings/settings_screen.dart';

/// One entry in the Home top-right menu. The list below is the single
/// registry for that menu, so the AI Bug Hunter can check it for duplicates.
@immutable
class CommandMenuEntry {
  const CommandMenuEntry({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.builder,
  });

  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final WidgetBuilder builder;
}

/// Home top-right menu: one entry per function, no nested duplicates.
final List<CommandMenuEntry> commandMenuEntries = List.unmodifiable([
  CommandMenuEntry(
    id: 'settings',
    title: 'Settings',
    subtitle: 'AI Intelligence Engine, voice, permissions and tools',
    icon: Icons.settings_outlined,
    builder: (_) => const SettingsScreen(),
  ),
  CommandMenuEntry(
    id: 'project-center',
    title: 'Project Center',
    subtitle: 'Your projects, recent JARVIS sessions, backup and restore',
    icon: Icons.folder_special_outlined,
    builder: (_) => const ProjectCenterScreen(),
  ),
  CommandMenuEntry(
    id: 'bug-hunter',
    title: 'AI Bug Hunter',
    subtitle: 'Run Full System Audit: read-only checks with evidence',
    icon: Icons.bug_report_outlined,
    builder: (_) => const BugHunterScreen(),
  ),
]);

/// Opens the top-right menu as a bottom sheet and pushes the chosen screen.
Future<void> showCommandMenu(BuildContext context,
    {List<CommandMenuEntry>? entries}) async {
  final items = entries ?? commandMenuEntries;
  final chosen = await showModalBottomSheet<CommandMenuEntry>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ListView(
        key: const ValueKey('command-menu'),
        shrinkWrap: true,
        children: [
          for (final e in items)
            ListTile(
              key: ValueKey('command-menu-${e.id}'),
              leading: Icon(e.icon),
              title: Text(e.title),
              subtitle: Text(e.subtitle),
              onTap: () => Navigator.of(ctx).pop(e),
            ),
        ],
      ),
    ),
  );
  if (chosen == null || !context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute<void>(builder: chosen.builder));
}
