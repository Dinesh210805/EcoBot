class Facility {
  final int? id;
  final String name;
  final String address;
  final String? city;
  final String? pinCode;
  final String? phone;
  final double? latitude;
  final double? longitude;
  final List<String> acceptedCategories;
  final bool verified;
  final double? distanceKm;

  Facility({
    this.id,
    required this.name,
    required this.address,
    this.city,
    this.pinCode,
    this.phone,
    this.latitude,
    this.longitude,
    required this.acceptedCategories,
    required this.verified,
    this.distanceKm,
  });

  factory Facility.fromMap(Map<String, dynamic> map) {
    return Facility(
      id: map['id'],
      name: map['name'] ?? '',
      address: map['address'] ?? '',
      city: map['city'],
      pinCode: map['pin_code'],
      phone: map['phone'],
      latitude: map['latitude']?.toDouble(),
      longitude: map['longitude']?.toDouble(),
      acceptedCategories: List<String>.from(
        map['accepted_categories'] is String
            ? (map['accepted_categories'] as String).split(',')
            : map['accepted_categories'] ?? [],
      ),
      verified: map['verified'] == true || map['verified'] == 1,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'address': address,
      'city': city,
      'pin_code': pinCode,
      'phone': phone,
      'latitude': latitude,
      'longitude': longitude,
      'accepted_categories': acceptedCategories.join(','),
      'verified': verified ? 1 : 0,
    };
  }
}
