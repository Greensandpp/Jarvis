import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import 'brief_location.dart';

class BriefLocationControls extends StatelessWidget {
  const BriefLocationControls({
    super.key,
    required this.location,
    required this.enabled,
    required this.update,
  });

  final BriefLocation location;
  final bool enabled;
  final Future<void> Function(Future<void> Function()) update;

  Future<void> _manual(BuildContext context) async {
    final selected = await showDialog<BriefMarket>(
      context: context,
      builder: (_) => _ManualMarketDialog(location.market),
    );
    if (selected != null) {
      await update(() => BriefLocationService.instance.setManual(selected));
    }
  }

  @override
  Widget build(BuildContext context) {
    final market = location.market;
    final at = location.detectedAt;
    final current = location.currentAt(DateTime.now());
    return ExpansionTile(
      title: Text(current?.label ?? 'Location unavailable'),
      subtitle: Text(
        [
          if (location.manual)
            'Manual market'
          else if (location.auto)
            'Automatic · approximate'
          else
            'Set Daily Brief location',
          if (current?.zone case final zone?) zone,
          if (current != null && current.zone == null)
            'Market timezone unavailable',
          if (!location.manual && market != null && at != null)
            '${current == null ? 'Last verified ${market.label} · ' : 'Detected '}${at.toLocal().toString().split('.').first} (device time)',
          if (location.status == 'PERMISSION_DENIED')
            'Location permission denied',
        ].join(' · '),
      ),
      children: [
        const ListTile(
          subtitle: Text(
            'Automatic mode requests Android approximate location in the foreground. '
            'Android’s geocoder resolves the locality. Weather and news lookups may share the city if enabled.',
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonal(
              onPressed: enabled
                  ? () => update(() async {
                      await BriefLocationService.instance.refresh(
                        enable: true,
                        force: true,
                      );
                    })
                  : null,
              child: const Text('Use automatic'),
            ),
            OutlinedButton(
              onPressed: enabled ? () => _manual(context) : null,
              child: const Text('Set manual city'),
            ),
            if (location.auto)
              OutlinedButton(
                onPressed: enabled
                    ? () => update(() async {
                        await BriefLocationService.instance.refresh(
                          force: true,
                        );
                      })
                    : null,
                child: const Text('Refresh location'),
              ),
            if (location.status == 'PERMISSION_DENIED')
              TextButton(
                onPressed: enabled ? openAppSettings : null,
                child: const Text('Android permissions'),
              ),
            if (location.manual || location.auto)
              TextButton(
                onPressed: enabled
                    ? () => update(BriefLocationService.instance.clear)
                    : null,
                child: const Text('Clear location'),
              ),
          ],
        ),
      ],
    );
  }
}

class _ManualMarketDialog extends StatefulWidget {
  const _ManualMarketDialog(this.market);

  final BriefMarket? market;
  @override
  State<_ManualMarketDialog> createState() => _ManualMarketDialogState();
}

class _ManualMarketDialogState extends State<_ManualMarketDialog> {
  late String city = widget.market?.city ?? '';
  late String district = widget.market?.district ?? '';
  late String state = widget.market?.state ?? '';
  late String country = widget.market?.country ?? '';
  String? error;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Set Daily Brief market'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (name, value, set)
              in <(String, String, void Function(String))>[
                ('City', city, (v) => city = v),
                ('District (optional)', district, (v) => district = v),
                ('State or region', state, (v) => state = v),
                ('Two-letter country code', country, (v) => country = v),
              ])
            TextFormField(
              initialValue: value,
              onChanged: set,
              decoration: InputDecoration(labelText: name),
            ),
          if (error != null) Text(error!),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          try {
            Navigator.pop(
              context,
              BriefMarket(city, state, country, district: district),
            );
          } on FormatException catch (e) {
            setState(() => error = e.message);
          }
        },
        child: const Text('Save city'),
      ),
    ],
  );
}
