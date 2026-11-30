import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'metals_brief.dart';
import 'metals_research.dart';
import 'pink_sheet_metals.dart';

class MetalsResearchScreen extends StatefulWidget {
  const MetalsResearchScreen({super.key});
  @override
  State<MetalsResearchScreen> createState() => _MetalsResearchScreenState();
}

class _MetalsResearchScreenState extends State<MetalsResearchScreen> {
  final _loader = MetalsResearchLoader();
  MetalsResearch? _data;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _loader.close();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final data = await _loader.load(DateTime.now());
      if (mounted) setState(() => _data = data);
    } catch (_) {
      if (mounted)
        setState(() => _error = 'Reference sources could not be checked.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _link(String title, Uri uri, [String? subtitle]) => ListTile(
    title: Text(title),
    subtitle: subtitle == null ? null : Text(subtitle),
    trailing: const Icon(Icons.open_in_new, size: 18),
    onTap: () => launchUrl(uri, mode: LaunchMode.externalApplication),
  );

  String _change(double now, double before) =>
      '${((now - before) * 100 / before).toStringAsFixed(2)}%';

  @override
  Widget build(BuildContext context) {
    final latest = pinkSheetMonthly.last;
    final data = _data;
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: const Text('Metals research')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          FilledButton.icon(
            onPressed: _busy ? null : _refresh,
            icon: const Icon(Icons.refresh),
            label: const Text('Refresh public references'),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null) Text(_error!),
          if (data != null && data.unavailable.isNotEmpty)
            Text('Unavailable · ${data.unavailable.join(', ')}'),
          const ListTile(
            title: Text('International spot · USD per troy ounce'),
            subtitle: Text(
              'Gold API reference. These quotes do not enter local retail signals.',
            ),
          ),
          if (data == null || data.spot.isEmpty)
            const Text('Spot reference unavailable.'),
          if (data != null)
            for (final (quote, cached) in data.spot)
              ListTile(
                title: Text(
                  '${quote.symbol}USD · ${quote.usd.toStringAsFixed(3)}',
                ),
                subtitle: Text(
                  '${metalsTime(quote.asOf)} · ${isSpotCurrent(quote, now) ? 'Current reference' : 'Historical reference'}${cached ? ' · Cached' : ''}',
                ),
              ),
          const Divider(),
          _link(
            'World Bank Pink Sheet',
            Uri.https('www.worldbank.org', '/en/research/commodity-markets'),
            'Monthly global averages · USD per troy ounce · through ${latest.$1} · World Bank Prospects Group · CC BY 4.0',
          ),
          for (final months in [1, 3, 12])
            Builder(
              builder: (_) {
                final earlier =
                    pinkSheetMonthly[pinkSheetMonthly.length - 1 - months];
                return ListTile(
                  title: Text('$months-month change'),
                  subtitle: Text(
                    'Gold ${_change(latest.$2, earlier.$2)} · Silver ${_change(latest.$3, earlier.$3)}\n${earlier.$1} to ${latest.$1}',
                  ),
                );
              },
            ),
          ExpansionTile(
            title: const Text('Monthly history'),
            children: [
              for (final row in pinkSheetMonthly.reversed)
                ListTile(
                  title: Text(row.$1),
                  subtitle: Text('Gold ${row.$2} · Silver ${row.$3}'),
                ),
            ],
          ),
          const Divider(),
          _link(
            'India bullion benchmark · IBJA',
            Uri.https('ibjarates.com', '/'),
            'National benchmark source page. Automated licensing remains unverified.',
          ),
          _link(
            'MCX futures · exchange reports',
            Uri.https('www.mcxindia.com', '/market-data/bhavcopy'),
            'Contract-specific futures. Open the exchange report or import evidence you are authorized to use.',
          ),
          const Divider(),
          const ListTile(title: Text('Global official policy news')),
          if (data == null || data.news.isEmpty)
            const Text('No verified policy headlines loaded.'),
          if (data != null)
            for (final item in data.news)
              _link(
                item.title,
                item.url,
                '${item.publisher} · ${metalsTime(item.date)}',
              ),
          const Divider(),
          _link(
            'Lab-made gold · CERN ALICE result',
            cernResearch,
            '8 May 2025 · published laboratory observation. No commercial-supply conclusion.',
          ),
          if (data == null || data.science.isEmpty)
            const Text('No additional matching research metadata loaded.'),
          if (data != null)
            for (final item in data.science)
              _link(
                item.title,
                item.url,
                '${item.publisher} · ${metalsDay(item.date)}',
              ),
        ],
      ),
    );
  }
}
