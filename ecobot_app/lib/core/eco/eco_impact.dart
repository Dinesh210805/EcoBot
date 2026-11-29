const Map<String, int> _scrapRates = {
  'wet_waste': 0,
  'dry_waste': 15,
  'hazardous': 0,
  'e_waste': 50,
  'sanitary': 0,
  'construction': 25,
  'non_recyclable': 0,
};

const Map<String, String> _scrapTips = {
  'wet_waste': 'Best for composting — not sold as scrap',
  'dry_waste': 'Sell to kabadiwala at ₹15–480/kg depending on material',
  'hazardous': 'Do not sell — dispose at authorized center',
  'e_waste': 'Sell on Cashify/Karma Recycling for ₹500–2,000',
  'sanitary': 'Wrap and dispose in black bin — not recyclable',
  'construction': 'Sell to C&D waste recycler at ₹25–50/kg',
  'non_recyclable': 'Not recoverable — goes to landfill',
};

int scrapValue(String category, {int quantityKg = 1}) {
  return (_scrapRates[category] ?? 0) * quantityKg;
}

String scrapTip(String category) {
  return _scrapTips[category] ?? 'Check with local scrap dealer';
}

double co2SavedPerInference = 0.5;

double co2Saved(bool isOnDevice) => isOnDevice ? co2SavedPerInference : 0;

int organismsSavedPerKgCO2 = 1;

int organismsSaved(double totalCO2Grams) => (totalCO2Grams / 0.5).round();

String co2Equivalent(double gramsCO2) {
  if (gramsCO2 < 1) return 'Less than 1g';
  if (gramsCO2 < 1000) return '${gramsCO2.toStringAsFixed(1)}g CO₂';
  return '${(gramsCO2 / 1000).toStringAsFixed(2)}kg CO₂';
}

String? impactMessage(double totalCO2Grams) {
  if (totalCO2Grams < 1) return null;
  final organisms = totalCO2Grams ~/ 0.5;
  if (organisms < 10) return 'Saved ~$organisms micro-organisms today!';
  if (organisms < 100)
    return 'Your grove has $organisms tiny helpers thriving!';
  if (organisms < 1000)
    return 'Over $organisms organisms saved — a small ecosystem!';
  return '$organisms+ organisms protected — you\'re a real eco-hero!';
}

const Map<String, int> _kgPerCategory = {
  'wet_waste': 1,
  'dry_waste': 1,
  'hazardous': 1,
  'e_waste': 0,
  'sanitary': 0,
  'construction': 5,
  'non_recyclable': 1,
};

int estimatedKg(String category) => _kgPerCategory[category] ?? 1;

const Map<String, String> _sellUrls = {
  'dry_waste': 'https://www.thekabadiwala.com',
  'e_waste': 'https://www.cashify.in/recycle-old-mobile-phone',
};

String? sellUrl(String category) => _sellUrls[category];
