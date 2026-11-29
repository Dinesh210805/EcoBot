import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:ecobot_app/core/db/app_database.dart';
import 'package:ecobot_app/providers.dart';
import 'package:intl/intl.dart';

const _darkTileUrl =
    'https://a.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}{r}.png';
const _indiaCenter = LatLng(20.5937, 78.9629);

class MapScreen extends ConsumerStatefulWidget {
  const MapScreen({super.key});

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen> {
  final MapController _mapController = MapController();
  List<Map<String, dynamic>> _facilities = [];
  bool _loading = false;
  bool _initialized = false;
  String? _selectedCategory;
  late LatLng _currentCenter;
  LatLng? _userLocation;
  bool _locationLoading = false;

  @override
  void initState() {
    super.initState();
    _currentCenter = _indiaCenter;
    _initLocation();
  }

  Future<void> _initLocation() async {
    final location = await ref
        .read(locationServiceProvider)
        .determineLocation();
    if (location != null && mounted) {
      setState(() {
        _currentCenter = location.latLng;
        _userLocation = location.latLng;
        _initialized = true;
      });
      _mapController.move(_currentCenter, 13);
    } else if (mounted) {
      setState(() => _initialized = true);
    }
    _loadFacilities();
  }

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _loadFacilities() async {
    setState(() => _loading = true);
    _facilities = await AppDatabase.getNearbyFacilities(
      _currentCenter.latitude,
      _currentCenter.longitude,
      category: _selectedCategory,
    );
    setState(() => _loading = false);
  }

    Future<void> _centerOnUser() async {
    setState(() => _locationLoading = true);
    try {
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied)
        permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always) {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
          ),
        );
        _userLocation = LatLng(pos.latitude, pos.longitude);
        _currentCenter = _userLocation!;
        _mapController.move(_currentCenter, 14);
        await ref
            .read(locationServiceProvider)
            .savePreferredLocation(pos.latitude, pos.longitude);
        await _loadFacilities();
      }
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Could not get location')));
    }
    setState(() => _locationLoading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(
        scaffoldBackgroundColor: const Color(0xFF0A0A0A),
        cardColor: const Color(0xFF1A1A1A),
        colorScheme: Theme.of(
          context,
        ).colorScheme.copyWith(surface: const Color(0xFF0A0A0A)),
      ),
      // Single view: the grievance tab was removed along with the complaint
      // feature, which logged reports to a local table that nothing ever read.
      child: _buildFacilitiesTab(),
    );
  }

  Widget _buildFacilitiesTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _filterChip('All', null),
                      _filterChip('Dry Waste', 'dry_waste'),
                      _filterChip('E-Waste', 'e_waste'),
                      _filterChip('Hazardous', 'hazardous'),
                    ],
                  ),
                ),
              ),
              IconButton(
                icon: _locationLoading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF34d399),
                        ),
                      )
                    : const Icon(Icons.my_location, color: Color(0xFF6ee7b7)),
                onPressed: _locationLoading ? null : _centerOnUser,
              ),
            ],
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: _currentCenter,
                  initialZoom: 13,
                  onMapEvent: (event) {
                    if (event is MapEventMoveEnd) {
                      _currentCenter = event.camera.center;
                      _loadFacilities();
                    }
                  },
                ),
                children: [
                  TileLayer(
                    urlTemplate: _darkTileUrl,
                    userAgentPackageName: 'com.ecobot.app',
                  ),
                  if (_userLocation != null)
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: _userLocation!,
                          width: 40,
                          height: 40,
                          child: const Icon(
                            Icons.my_location,
                            color: Color(0xFF34d399),
                            size: 40,
                          ),
                        ),
                      ],
                    ),
                  MarkerLayer(
                    markers: _facilities.map((f) {
                      final lat = (f['latitude'] as num?)?.toDouble() ?? 0;
                      final lon = (f['longitude'] as num?)?.toDouble() ?? 0;
                      final verified = f['verified'] == 1;
                      return Marker(
                        point: LatLng(lat, lon),
                        width: 40,
                        height: 40,
                        child: GestureDetector(
                          onTap: () => _showFacilityDetail(f),
                          child: Icon(
                            Icons.location_pin,
                            color: verified
                                ? const Color(0xFF34d399)
                                : const Color(0xFFfbbf24).withAlpha(180),
                            size: 36,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
              if (_loading)
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: LinearProgressIndicator(color: Color(0xFF34d399)),
                ),
              if (!_initialized)
                const Positioned.fill(
                  child: Center(
                    child: CircularProgressIndicator(color: Color(0xFF34d399)),
                  ),
                ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          color: const Color(0xFF0A0A0A),
          child: Text(
            '${_facilities.length} facilities found',
            style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
          ),
        ),
      ],
    );
  }

    Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: Color(0xFF9CA3AF)),
        ),
      ],
    );
  }

  Widget _filterChip(String label, String? category) {
    final selected = _selectedCategory == category;
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: FilterChip(
        label: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: selected ? Colors.black : const Color(0xFF9CA3AF),
          ),
        ),
        selected: selected,
        onSelected: (val) {
          setState(() => _selectedCategory = category);
          _loadFacilities();
        },
        selectedColor: const Color(0xFF34d399),
        backgroundColor: const Color(0xFF1A1A1A),
        side: BorderSide(
          color: selected ? const Color(0xFF34d399) : const Color(0xFF2A2A2A),
        ),
      ),
    );
  }

  void _showFacilityDetail(Map<String, dynamic> facility) {
    final lat = (facility['latitude'] as num?)?.toDouble();
    final lon = (facility['longitude'] as num?)?.toDouble();
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1A1A1A),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              facility['name'] ?? '',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              facility['address'] ?? '',
              style: const TextStyle(color: Color(0xFF9CA3AF)),
            ),
            Text(
              '${facility['city'] ?? ''} - ${facility['pin_code'] ?? ''}',
              style: const TextStyle(color: Color(0xFF9CA3AF)),
            ),
            if (facility['phone'] != null)
              Text(
                'Phone: ${facility['phone']}',
                style: const TextStyle(color: Color(0xFF9CA3AF)),
              ),
            const SizedBox(height: 8),
            Text(
              'Accepted: ${facility['accepted_categories'] ?? ''}',
              style: const TextStyle(color: Color(0xFF9CA3AF)),
            ),
            Text(
              '${(facility['distance_km'] as num?)?.toStringAsFixed(1) ?? "?"} km away',
              style: const TextStyle(color: Color(0xFF9CA3AF)),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                if (lat != null && lon != null)
                  ElevatedButton.icon(
                    onPressed: () => launchUrl(
                      Uri.parse(
                        'https://www.google.com/maps/dir/?api=1&destination=$lat,$lon',
                      ),
                    ),
                    icon: const Icon(Icons.navigation),
                    label: const Text('Navigate'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF059669),
                    ),
                  ),
                const SizedBox(width: 12),
                if (facility['phone'] != null)
                  OutlinedButton.icon(
                    onPressed: () =>
                        launchUrl(Uri.parse('tel:${facility['phone']}')),
                    icon: const Icon(Icons.phone),
                    label: const Text('Call'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF34d399),
                      side: const BorderSide(color: Color(0xFF34d399)),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  }
