import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:ecobot_app/core/db/app_database.dart';
import 'package:ecobot_app/core/geo/facility_ranking.dart';
import 'package:ecobot_app/core/services/connectivity_service.dart';
import 'package:ecobot_app/core/ui/bin_style.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/providers.dart';

/// Authorised drop-off points: a list that works offline, a map when online.
///
/// - Contract: opening the tab never asks for location; "Use my location"
///   does. The category filter starts from `nearbyCategoryProvider`.
/// - Reads: `facilities` (via `AppDatabase.facilities`), the saved location.
///   The map's tiles are the only network use, and only when online.
class NearbyScreen extends ConsumerStatefulWidget {
  const NearbyScreen({super.key});

  @override
  ConsumerState<NearbyScreen> createState() => _NearbyScreenState();
}

class _NearbyScreenState extends ConsumerState<NearbyScreen> {
  List<Map<String, Object?>> _all = const [];
  LatLng? _location;
  bool _locating = false;
  bool _showMap = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await AppDatabase.facilities();
    final saved = await ref.read(locationServiceProvider).saved();
    if (!mounted) return;
    setState(() {
      _all = rows;
      _location = saved;
    });
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    final here = await ref.read(locationServiceProvider).current();
    if (!mounted) return;
    setState(() {
      _locating = false;
      _location = here ?? _location;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final category = ref.watch(nearbyCategoryProvider);
    final rows = [
      for (final row in _all)
        if (category == null || (row['accepts'] as List).contains(category))
          row,
    ];
    final ranked = rankFacilities(rows, from: _location);
    final categories = {
      for (final row in _all) ...(row['accepts'] as List).cast<String>(),
    }.toList()..sort();
    final connectivity = ref.watch(connectivityServiceProvider);

    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              _chip(l10n.filterAll, category == null, null),
              for (final value in categories)
                _chip(l10n.binName(value), category == value, value),
            ],
          ),
        ),
        _LocationBar(
          located: _location != null,
          busy: _locating,
          onLocate: _locate,
          mapToggle: StreamBuilder<ConnectivityStatus>(
            stream: connectivity.statusStream,
            initialData: connectivity.currentStatus,
            builder: (context, status) {
              if (status.data != ConnectivityStatus.online) {
                return const SizedBox.shrink();
              }
              return TextButton.icon(
                onPressed: () => setState(() => _showMap = !_showMap),
                icon: Icon(_showMap ? Icons.list_rounded : Icons.map_rounded),
                label: Text(_showMap ? l10n.showList : l10n.showMap),
              );
            },
          ),
        ),
        Expanded(
          child: ranked.isEmpty
              ? Center(child: Text(l10n.noFacilities))
              : _showMap
              ? _FacilityMap(facilities: ranked, here: _location)
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  itemCount: ranked.length,
                  itemBuilder: (context, index) =>
                      _FacilityCard(facility: ranked[index]),
                ),
        ),
      ],
    );
  }

  Widget _chip(String label, bool selected, String? value) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) =>
            ref.read(nearbyCategoryProvider.notifier).state = value,
      ),
    );
  }
}

/// "Use my location", or the hint that location sorts the list.
class _LocationBar extends StatelessWidget {
  const _LocationBar({
    required this.located,
    required this.busy,
    required this.onLocate,
    required this.mapToggle,
  });

  final bool located;
  final bool busy;
  final VoidCallback onLocate;
  final Widget mapToggle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          Expanded(
            child: TextButton.icon(
              onPressed: busy ? null : onLocate,
              icon: busy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location_rounded),
              label: Text(located ? l10n.useMyLocation : l10n.turnOnLocation),
            ),
          ),
          mapToggle,
        ],
      ),
    );
  }
}

/// One facility: name, distance or city, what it accepts, source, actions.
class _FacilityCard extends StatelessWidget {
  const _FacilityCard({required this.facility});

  final RankedFacility facility;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final row = facility.row;
    final text = Theme.of(context).textTheme;
    final distance = facility.distanceKm;
    final accepts = (row['accepts'] as List).cast<String>();
    final phone = row['phone'] as String?;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(row['name'] as String, style: text.titleMedium),
            Text(
              distance != null
                  ? l10n.distanceKm(distance.toStringAsFixed(1))
                  : (row['city'] as String? ?? ''),
            ),
            if (row['address'] != null) Text(row['address'] as String),
            const SizedBox(height: 4),
            Wrap(
              spacing: 12,
              children: [
                for (final category in accepts)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        binStyleFor(category).icon,
                        size: 18,
                        color: binStyleFor(category).color,
                      ),
                      const SizedBox(width: 4),
                      Text(l10n.binName(category)),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              l10n.sourceLine(
                row['source'] as String,
                row['source_date'] as String,
              ),
              style: text.bodySmall,
            ),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () => launchUrl(
                    Uri.parse(
                      'https://www.google.com/maps/dir/?api=1&destination='
                      '${row['lat']},${row['lng']}',
                    ),
                    mode: LaunchMode.externalApplication,
                  ),
                  icon: const Icon(Icons.directions_rounded),
                  label: Text(l10n.directions),
                ),
                if (phone != null && phone.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => launchUrl(Uri.parse('tel:$phone')),
                    icon: const Icon(Icons.call_rounded),
                    label: Text(l10n.call),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The same facilities on an OpenStreetMap map. Shown only when online.
class _FacilityMap extends StatelessWidget {
  const _FacilityMap({required this.facilities, required this.here});

  final List<RankedFacility> facilities;
  final LatLng? here;

  @override
  Widget build(BuildContext context) {
    final points = [
      for (final facility in facilities)
        LatLng(
          (facility.row['lat'] as num).toDouble(),
          (facility.row['lng'] as num).toDouble(),
        ),
    ];
    final scheme = Theme.of(context).colorScheme;
    return FlutterMap(
      options: MapOptions(initialCenter: here ?? points.first, initialZoom: 11),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.ecobot.app',
        ),
        MarkerLayer(
          markers: [
            for (var i = 0; i < points.length; i++)
              Marker(
                point: points[i],
                width: 40,
                height: 40,
                child: Tooltip(
                  message: facilities[i].row['name'] as String,
                  child: Icon(
                    Icons.location_pin,
                    color: scheme.primary,
                    size: 40,
                  ),
                ),
              ),
            if (here != null)
              Marker(
                point: here!,
                child: Icon(Icons.my_location_rounded, color: scheme.tertiary),
              ),
          ],
        ),
        const SimpleAttributionWidget(
          source: Text('OpenStreetMap contributors'),
        ),
      ],
    );
  }
}
