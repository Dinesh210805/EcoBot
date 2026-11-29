class WasteItem {
  final int? id;
  final String name;
  final String category;
  final String binColor;
  final String binLabel;
  final bool recyclable;
  final bool hazardous;
  final bool specialFacilityRequired;
  final List<String> aliases;
  final List<String> preparationSteps;

  WasteItem({
    this.id,
    required this.name,
    required this.category,
    required this.binColor,
    required this.binLabel,
    required this.recyclable,
    required this.hazardous,
    required this.specialFacilityRequired,
    required this.aliases,
    required this.preparationSteps,
  });

  factory WasteItem.fromMap(Map<String, dynamic> map) {
    return WasteItem(
      id: map['id'],
      name: map['name'] ?? '',
      category: map['category'] ?? '',
      binColor: map['bin_color'] ?? '',
      binLabel: map['bin_label'] ?? '',
      recyclable: map['recyclable'] == true || map['recyclable'] == 1,
      hazardous: map['hazardous'] == true || map['hazardous'] == 1,
      specialFacilityRequired:
          map['special_facility_required'] == true ||
          map['special_facility_required'] == 1,
      aliases: map['aliases'] is String
          ? (map['aliases'] as String).split(',')
          : List<String>.from(map['aliases'] ?? []),
      preparationSteps: map['preparation_steps'] is String
          ? (map['preparation_steps'] as String).split('|')
          : List<String>.from(map['preparation_steps'] ?? []),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'category': category,
      'bin_color': binColor,
      'bin_label': binLabel,
      'recyclable': recyclable ? 1 : 0,
      'hazardous': hazardous ? 1 : 0,
      'special_facility_required': specialFacilityRequired ? 1 : 0,
      'aliases': aliases.join(','),
      'preparation_steps': preparationSteps.join('|'),
    };
  }
}
