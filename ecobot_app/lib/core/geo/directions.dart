/// The maps link for "Directions" to a facility row.
///
/// - Contract: goes to the coordinates when the row says they are the site
///   itself (`exact`). Otherwise it searches "`name, address`", so the maps app
///   finds the real site: many CPCB rows are placed only at district level, and
///   navigating to that pin would mislead. A row without an address uses its
///   coordinates. Every value is URL-encoded.
Uri directionsUrl(Map<String, Object?> row) {
  final address = (row['address'] as String? ?? '').trim();
  final destination = row['exact'] == 1 || address.isEmpty
      ? '${row['lat']},${row['lng']}'
      : '${row['name']}, $address';
  return Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    'destination': destination,
  });
}

/// A maps search for places near the user that EcoBot's list may miss.
///
/// - Contract: carries only the words for [category] (null: any waste), never
///   the user's location; the maps app finds "near me" itself.
Uri nearbySearchUrl(String? category) {
  final words = switch (category) {
    'e_waste' => 'e-waste recycler',
    'hazardous' => 'battery and e-waste collection',
    'construction' => 'construction waste collection',
    'wet_waste' => 'compost',
    _ => 'scrap dealer',
  };
  return Uri.https('www.google.com', '/maps/search/', {
    'api': '1',
    'query': '$words near me',
  });
}
