/// The maps link for "Directions" to a facility row.
///
/// - Contract: searches "`name, address`" when the row has an address, so
///   the maps app finds the real site; many CPCB rows are placed only at
///   district level, and navigating to that pin would mislead. Falls back to
///   the row's coordinates. Every value is URL-encoded.
Uri directionsUrl(Map<String, Object?> row) {
  final address = (row['address'] as String? ?? '').trim();
  final destination = address.isEmpty
      ? '${row['lat']},${row['lng']}'
      : '${row['name']}, $address';
  return Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    'destination': destination,
  });
}
