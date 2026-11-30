import 'package:flutter/material.dart';

import '../one/architecture.dart';
import '../one/customization.dart';
import 'brain/control_center_screen.dart';
import 'brain/one_read_only_workspace.dart';
import 'bug_hunter/bug_hunter_screen.dart';
import 'project_center/project_center_screen.dart';
import 'settings/settings_screen.dart';

/// One entry in the GreenSoil ONE Command Center menu (opened from Home's
/// top-left and top-right controls; both open this same menu). The list below
/// is the single registry, so the AI Bug Hunter can check it for duplicates.
/// An entry either opens a screen ([builder]) or runs a host action named by
/// its [id] (for example Home and Personal Assistant, which use Home's sheets).
@immutable
class CommandMenuEntry {
  const CommandMenuEntry({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    this.builder,
  });

  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final WidgetBuilder? builder;
}

/// Order and names follow the recovered ONE Complete QA 1.5.1 menu, plus
/// Customization Studio and AI Bug Hunter (master prompt).
final List<CommandMenuEntry> commandMenuEntries = List.unmodifiable([
  const CommandMenuEntry(id: 'home', title: 'Home', subtitle: 'JARVIS', icon: Icons.home_outlined),
  CommandMenuEntry(
    id: 'mission-control',
    title: 'AI Intelligence & Mission Control',
    subtitle: 'AI engine, providers, memory, voice and diagnostics',
    icon: Icons.psychology_outlined,
    builder: (_) => const ControlCenterScreen(),
  ),
  CommandMenuEntry(
    id: 'architecture',
    title: 'JARVIS Architecture',
    subtitle: 'Agents, debate and arbiter; intro and recorded evidence',
    icon: Icons.hub_outlined,
    builder: (_) => const ArchitectureScreen(),
  ),
  CommandMenuEntry(
    id: 'trading-center',
    title: 'Trading Center',
    subtitle: 'Groww PAPER / PB7 · read-only',
    icon: Icons.candlestick_chart,
    builder: (_) => const OneReadOnlyWorkspace(initialTrading: true),
  ),
  const CommandMenuEntry(
    id: 'personal-assistant',
    title: 'Personal Assistant',
    subtitle: 'Daily Brief, gold and silver, tasks, calendar, notes',
    icon: Icons.person_outline,
  ),
  CommandMenuEntry(
    id: 'memory',
    title: 'ONE Memory & History',
    subtitle: 'Approved memory, corrections and backup',
    icon: Icons.memory_outlined,
    builder: (_) => const OneMemoryScreen(),
  ),
  CommandMenuEntry(
    id: 'project-center',
    title: 'Project Center',
    subtitle: 'Your projects, recent JARVIS sessions, backup and restore',
    icon: Icons.folder_open_outlined,
    builder: (_) => const ProjectCenterScreen(),
  ),
  CommandMenuEntry(
    id: 'customization',
    title: 'Customization Studio',
    subtitle: '42 original models, colours, glow, size, animation',
    icon: Icons.tune,
    builder: (_) => const OneCustomizationStudio(),
  ),
  CommandMenuEntry(
    id: 'bug-hunter',
    title: 'AI Bug Hunter',
    subtitle: 'Run Full System Audit: read-only checks with evidence',
    icon: Icons.bug_report_outlined,
    builder: (_) => const BugHunterScreen(),
  ),
  CommandMenuEntry(
    id: 'settings',
    title: 'System Settings',
    subtitle: 'AI Intelligence Engine, voice, permissions and tools',
    icon: Icons.settings_outlined,
    builder: (_) => const SettingsScreen(),
  ),
]);

/// The menu body. [actions] supplies the host actions for entries without a
/// builder; [close] is called before opening anything (closes the drawer).
List<Widget> commandMenuTiles(BuildContext context,
    {required Map<String, VoidCallback> actions, VoidCallback? close, List<CommandMenuEntry>? entries}) => [
  for (final e in entries ?? commandMenuEntries)
    ListTile(
      key: ValueKey('command-menu-${e.id}'),
      leading: Icon(e.icon),
      title: Text(e.title),
      subtitle: Text(e.subtitle, style: const TextStyle(fontSize: 11)),
      onTap: () {
        close?.call();
        final b = e.builder;
        if (b != null) {
          Navigator.of(context).push(MaterialPageRoute<void>(builder: b));
        } else {
          actions[e.id]?.call();
        }
      },
    ),
];
