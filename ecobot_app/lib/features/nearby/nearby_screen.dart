import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:ecobot_app/core/geo/directions.dart';
import 'package:ecobot_app/core/geo/facility_ranking.dart';
import 'package:ecobot_app/core/services/connectivity_service.dart';
import 'package:ecobot_app/core/ui/bin_style.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/providers.dart';
import 'package:ecobot_app/core/ui/glass_card.dart';
import 'package:ecobot_app/core/ui/eco_icons.dart';

/// Places that take waste: a list that works offline, a map when online.
///
/// - Contract: the first time the tab is opened it asks where the phone is and
///   sorts by distance; "Update my location" asks again. Without a location the
///   list is by city and the search box finds a town. The category filter
///   starts from `nearbyCategoryProvider`.
/// - Why [active]: `AppShell` builds every tab at launch, so asking in
///   `initState` would show the permission dialog before Nearby is opened.
/// - Reads: `facilities` (via `facilitiesProvider`), the saved location.
///   The map's tiles are the only network use, and only when online.
class NearbyScreen extends ConsumerStatefulWidget {
  const NearbyScreen({super.key, this.active = false});

  /// True while this tab is the one on screen.
  final bool active;

  @override
  ConsumerState<NearbyScreen> createState() => _NearbyScreenState();
}

class _NearbyScreenState extends ConsumerState<NearbyScreen> {
  /// Thousands of pins would freeze the map; the nearest ones are enough.
  static const _mapLimit = 100;

  List<Map<String, Object?>> _all = const [];
  LatLng? _location;
  bool _locating = false;
  bool _showMap = false;
  bool _asked = false;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
    _askOnce();
  }

  @override
  void didUpdateWidget(NearbyScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _askOnce();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _askOnce() {
    if (!widget.active || _asked) return;
    _asked = true;
    _locate();
  }

  Future<void> _load() async {
    final rows = await ref.read(facilitiesProvider.future);
    final saved = await ref.read(locationServiceProvider).saved();
    if (!mounted) return;
    setState(() {
      _all = rows;
      _location ??= saved;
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
        if ((category == null || (row['accepts'] as List).contains(category)) &&
            matchesPlace(row, _search.text))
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
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: l10n.searchPlaces,
              prefixIcon: const Icon(EcoIcons.search),
            ),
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
                icon: Icon(_showMap ? EcoIcons.list : EcoIcons.map),
                label: Text(_showMap ? l10n.showList : l10n.showMap),
              );
            },
          ),
        ),
        Expanded(
          child: _showMap && ranked.isNotEmpty
              // Above the glass bar, so the map's credit stays readable.
              ? SafeArea(
                  top: false,
                  child: _FacilityMap(
                    facilities: ranked.take(_mapLimit).toList(),
                    here: _location,
                  ),
                )
              : ListView.builder(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    0,
                    16,
                    16 + MediaQuery.paddingOf(context).bottom,
                  ),
                  itemCount: ranked.length + 1,
                  itemBuilder: (context, index) => index == 0
                      ? _ListNote(empty: ranked.isEmpty, category: category)
                      : _FacilityCard(facility: ranked[index - 1]),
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
                  : const Icon(EcoIcons.locate),
              label: Text(located ? l10n.useMyLocation : l10n.turnOnLocation),
            ),
          ),
          mapToggle,
        ],
      ),
    );
  }
}

/// Above the list: check before you go, and a maps search for what the list
/// does not know, such as the scrap dealer in the next street.
class _ListNote extends StatelessWidget {
  const _ListNote({required this.empty, required this.category});

  final bool empty;
  final String? category;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(empty ? l10n.noFacilities : l10n.checkBeforeYouGo),
          TextButton.icon(
            onPressed: () => launchUrl(
              nearbySearchUrl(category),
              mode: LaunchMode.externalApplication,
            ),
            icon: const Icon(EcoIcons.search),
            label: Text(l10n.searchInMaps),
          ),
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
    return GlassCard(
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
                      BinTile(category, size: 24),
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
                    directionsUrl(row),
                    mode: LaunchMode.externalApplication,
                  ),
                  icon: const Icon(EcoIcons.directions),
                  label: Text(l10n.directions),
                ),
                if (phone != null && phone.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => launchUrl(Uri.parse('tel:$phone')),
                    icon: const Icon(EcoIcons.call),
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
    return FlutterMap(
      options: MapOptions(
        initialCenter: here ?? points.first,
        initialZoom: 11,
        // A pinch turns the map by accident, and nothing turns it back.
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
      ),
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
                  child: const _MapDot(
                    EcoIcons.place,
                    Colors.black,
                    Colors.white,
                  ),
                ),
              ),
            if (here != null)
              Marker(
                point: here!,
                width: 40,
                height: 40,
                child: const _MapDot(
                  EcoIcons.locate,
                  Colors.white,
                  Colors.black,
                ),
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

/// A round map marker: places are black, the phone is white.
///
/// - Why not the theme's colours: the map tiles are light in both themes.
class _MapDot extends StatelessWidget {
  const _MapDot(this.icon, this.fill, this.ink);

  final IconData icon;
  final Color fill;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: fill,
          shape: BoxShape.circle,
          border: Border.all(color: ink, width: 2),
        ),
        child: Icon(icon, color: ink, size: 16),
      ),
    );
  }
}
