import 'package:ecobot_app/core/ai/classifier.dart';
import 'package:ecobot_app/models/waste_classification.dart';

class BundledClassifier implements Classifier {
  @override
  bool get isAvailable => true;
  @override
  String get sourceName => 'bundled';

  @override
  Future<WasteClassification?> classify(String itemName) async {
    final item = itemName.toLowerCase().trim();
    if (item.isEmpty) return null;

    final match = _classifyItem(item);
    final now = DateTime.now();

    return WasteClassification(
      id: now.millisecondsSinceEpoch.toString(),
      itemName: itemName,
      category: match.category,
      binColor: match.binColor,
      binLabel: match.binLabel,
      recyclable: match.recyclable,
      confidence: match.confidence,
      reason: match.reason,
      preparationSteps: match.preparationSteps,
      safetyNotes: match.safetyNotes,
      specialFacilityRequired: match.specialFacility,
      source: ClassificationSource.local,
      timestamp: now,
    );
  }

  _Match _classifyItem(String item) {
    for (final entry in _entries) {
      if (entry.matches(item)) return entry.match;
    }
    return _unknown;
  }
}

class _Match {
  final String category;
  final String binColor;
  final String binLabel;
  final bool recyclable;
  final String confidence;
  final String reason;
  final List<String> preparationSteps;
  final String? safetyNotes;
  final bool specialFacility;

  const _Match({
    required this.category,
    required this.binColor,
    required this.binLabel,
    this.recyclable = false,
    this.confidence = 'high',
    required this.reason,
    this.preparationSteps = const [],
    this.safetyNotes,
    this.specialFacility = false,
  });
}

class _Entry {
  final List<String> keywords;
  final _Match match;

  const _Entry(this.keywords, this.match);

  bool matches(String item) => keywords.any((k) => item.contains(k));
}

const _unknown = _Match(
  category: 'dry_waste',
  binColor: 'blue',
  binLabel: 'Dry Recyclable',
  confidence: 'low',
  reason: 'Item not found in local waste database. Try a more specific name.',
);

const _entries = <_Entry>[
  _Entry(
    [
      'newspaper',
      'news paper',
      'magazine',
      'journal',
      'paper roll',
      'old paper',
      'scrap paper',
    ],
    _Match(
      category: 'dry_waste',
      binColor: 'blue',
      binLabel: 'Dry Recyclable',
      recyclable: true,
      reason: 'Paper is fully recyclable. Remove staples and keep dry.',
      preparationSteps: [
        'Remove any plastic wrapping',
        'Keep dry and clean',
        'Stack flat or bundle',
      ],
    ),
  ),

  _Entry(
    [
      'cardboard',
      'carton',
      'corrugated',
      'box',
      'shipping box',
      'cereal box',
      'pizza box',
      'packaging box',
    ],
    _Match(
      category: 'dry_waste',
      binColor: 'blue',
      binLabel: 'Dry Recyclable',
      recyclable: true,
      reason: 'Cardboard is highly recyclable. Flatten before disposing.',
      preparationSteps: [
        'Flatten to save space',
        'Remove tape and labels',
        'Keep dry',
      ],
    ),
  ),

  _Entry(
    [
      'plastic bottle',
      'pet bottle',
      'water bottle',
      'soda bottle',
      'soft drink bottle',
      'mineral water',
    ],
    _Match(
      category: 'dry_waste',
      binColor: 'blue',
      binLabel: 'Dry Recyclable',
      recyclable: true,
      reason: 'PET bottles are valuable recyclables. Rinse before discarding.',
      preparationSteps: [
        'Empty all liquid',
        'Rinse thoroughly',
        'Remove cap and crush',
      ],
    ),
  ),

  _Entry(
    [
      'glass bottle',
      'beer bottle',
      'wine bottle',
      'spirits bottle',
      'liquor bottle',
      'glass jar',
      'mason jar',
      'pickle jar',
    ],
    _Match(
      category: 'dry_waste',
      binColor: 'blue',
      binLabel: 'Dry Recyclable',
      recyclable: true,
      reason: 'Glass is 100% recyclable infinitely without quality loss.',
      preparationSteps: ['Rinse clean', 'Remove metal lid', 'Do not break'],
    ),
  ),

  _Entry(
    [
      'steel',
      'aluminum can',
      'tin can',
      'soda can',
      'beer can',
      'canned food',
      'metal can',
      'tin foil',
      'aluminium',
      'aluminum',
    ],
    _Match(
      category: 'dry_waste',
      binColor: 'blue',
      binLabel: 'Dry Recyclable',
      recyclable: true,
      reason:
          'Metals are highly valuable recyclables. Rinse cans before recycling.',
      preparationSteps: ['Rinse clean', 'Crush if possible', 'Separate lids'],
    ),
  ),

  _Entry(
    [
      'plastic bag',
      'carry bag',
      'shopping bag',
      'polythene',
      'polybag',
      'cling wrap',
      'plastic wrap',
      'packaging wrap',
    ],
    _Match(
      category: 'dry_waste',
      binColor: 'blue',
      binLabel: 'Dry Recyclable',
      recyclable: true,
      reason: 'Plastic bags can be recycled at specialized collection points.',
      safetyNotes:
          'Do not put loose plastic bags in recycling — collect them together.',
      preparationSteps: ['Clean and dry', 'Collect multiple bags into one'],
    ),
  ),

  _Entry(
    [
      'plastic container',
      'tupperware',
      'takeaway box',
      'yogurt cup',
      'ice cream tub',
      'milk bottle',
      'shampoo bottle',
      'detergent bottle',
      'lotion bottle',
    ],
    _Match(
      category: 'dry_waste',
      binColor: 'blue',
      binLabel: 'Dry Recyclable',
      recyclable: true,
      reason:
          'Hard plastic containers are recyclable. Rinse before discarding.',
      preparationSteps: [
        'Empty contents',
        'Rinse clean',
        'Remove pump or nozzle',
      ],
    ),
  ),

  _Entry(
    [
      'book',
      'textbook',
      'notebook',
      'paperback',
      'hardcover',
      'spiral notebook',
      'exercise book',
    ],
    _Match(
      category: 'dry_waste',
      binColor: 'blue',
      binLabel: 'Dry Recyclable',
      recyclable: true,
      reason: 'Books are recyclable paper. Remove hard covers if present.',
      preparationSteps: [
        'Remove plastic cover',
        'Check if reusable first',
        'Remove binding for hardcovers',
      ],
    ),
  ),

  _Entry(
    [
      'envelope',
      'letter',
      'office paper',
      'printer paper',
      'a4 paper',
      'notepad',
      'writing paper',
      'document',
    ],
    _Match(
      category: 'dry_waste',
      binColor: 'blue',
      binLabel: 'Dry Recyclable',
      recyclable: true,
      reason: 'Office paper is high-grade recyclable material.',
      preparationSteps: [
        'Remove staples and paperclips',
        'Separate from plastic windows',
      ],
    ),
  ),

  _Entry(
    [
      'clothes',
      'clothing',
      'fabric',
      'textile',
      'shirt',
      'pant',
      'dress',
      'jean',
      'trouser',
      'jacket',
      'coat',
      't-shirt',
      'saree',
      'sari',
      'kurta',
      'dhoti',
      'shawl',
      'blanket',
      'bedsheet',
      'towel',
      'rag',
      'cloth',
    ],
    _Match(
      category: 'dry_waste',
      binColor: 'blue',
      binLabel: 'Dry Recyclable',
      recyclable: true,
      reason: 'Textiles can be reused or recycled. Donate wearable items.',
      preparationSteps: [
        'Clean before donating',
        'Separate wearable vs rag',
        'Cut into rags if damaged',
      ],
    ),
  ),

  _Entry(
    [
      'shoes',
      'footwear',
      'sneaker',
      'sandal',
      'slipper',
      'boot',
      'leather shoe',
    ],
    _Match(
      category: 'dry_waste',
      binColor: 'blue',
      binLabel: 'Dry Recyclable',
      recyclable: true,
      reason: 'Shoes can be recycled or refurbished. Donate if usable.',
      preparationSteps: [
        'Clean thoroughly',
        'Donate if wearable',
        'Check for recycling bins',
      ],
    ),
  ),

  _Entry(
    [
      'rubber',
      'tyre',
      'tire',
      'tube',
      'bicycle tube',
      'rubber mat',
      'rubber hose',
    ],
    _Match(
      category: 'dry_waste',
      binColor: 'blue',
      binLabel: 'Dry Recyclable',
      recyclable: true,
      reason:
          'Rubber items need specialized recycling. Tyres are often accepted at service stations.',
      specialFacility: true,
      preparationSteps: [
        'Take to tyre collection centre',
        'Separate metal rims',
      ],
    ),
  ),

  _Entry(
    [
      'fruit peel',
      'vegetable peel',
      'kitchen waste',
      'food scrap',
      'leftover',
      'cooked food',
      'rotten',
      'spoiled',
      'moldy',
    ],
    _Match(
      category: 'wet_waste',
      binColor: 'green',
      binLabel: 'Wet Waste',
      recyclable: false,
      reason:
          'Wet waste goes to composting. Great for making organic fertilizer.',
      preparationSteps: [
        'Drain excess water',
        'Chop into small pieces for faster composting',
        'Store in closed bin',
      ],
    ),
  ),

  _Entry(
    [
      'banana',
      'apple',
      'orange',
      'mango',
      'grape',
      'watermelon',
      'papaya',
      'guava',
      'pineapple',
      'pomegranate',
      'coconut shell',
      'coconut',
      'fruit',
      'vegetable',
      'tomato',
      'potato',
      'onion',
      'leafy',
      'spinach',
      'cabbage',
      'cauliflower',
      'carrot',
      'cucumber',
      'gourd',
      'pumpkin',
      'brinjal',
      'ladyfinger',
      'beans',
      'peas',
    ],
    _Match(
      category: 'wet_waste',
      binColor: 'green',
      binLabel: 'Wet Waste',
      recyclable: false,
      reason:
          'Fruits and vegetables are organic wet waste, ideal for composting.',
      preparationSteps: [
        'Use for composting',
        'Separate from plastic packaging',
      ],
    ),
  ),

  _Entry(
    [
      'eggshell',
      'egg shell',
      'nut shell',
      'peanut shell',
      'groundnut shell',
      'seed',
      'flower',
      'leaf',
      'leaves',
      'twig',
      'plant',
      'weed',
      'grass',
      'garden',
    ],
    _Match(
      category: 'wet_waste',
      binColor: 'green',
      binLabel: 'Wet Waste',
      recyclable: false,
      reason: 'Garden waste and natural shells compost well.',
      preparationSteps: [
        'Dry before composting',
        'Avoid chemically treated plants',
      ],
    ),
  ),

  _Entry(
    ['tea bag', 'used tea', 'coffee ground', 'coffee powder', 'spent coffee'],
    _Match(
      category: 'wet_waste',
      binColor: 'green',
      binLabel: 'Wet Waste',
      recyclable: false,
      reason:
          'Tea and coffee grounds are excellent for compost and garden soil.',
      preparationSteps: [
        'Open tea bags and empty contents',
        'Mix with dry leaves for balance',
      ],
    ),
  ),

  _Entry(
    [
      'cooked rice',
      'chapati',
      'roti',
      'bread',
      'biscuit',
      'cookie',
      'cake',
      'snack',
      'namkeen',
      'chips',
      'packet food',
    ],
    _Match(
      category: 'wet_waste',
      binColor: 'green',
      binLabel: 'Wet Waste',
      recyclable: false,
      reason:
          'Cooked food waste is wet organic matter suitable for composting.',
      preparationSteps: ['Remove packaging', 'Drain oil if present'],
    ),
  ),

  _Entry(
    [
      'battery',
      'aa battery',
      'aaa battery',
      'lithium battery',
      'lead acid',
      'alkaline',
      'button cell',
      'car battery',
      'inverter battery',
      'dry cell',
    ],
    _Match(
      category: 'hazardous',
      binColor: 'red',
      binLabel: 'Hazardous Waste',
      recyclable: false,
      confidence: 'high',
      reason:
          'Batteries contain toxic metals and acids. Never throw in regular bins.',
      safetyNotes: 'Do not crush or puncture. Tape terminals before disposal.',
      specialFacility: true,
      preparationSteps: [
        'Tape the positive terminal',
        'Place in a plastic bag',
        'Take to battery collection centre',
      ],
    ),
  ),

  _Entry(
    [
      'paint',
      'paint can',
      'paint tin',
      'thinner',
      'turpentine',
      'varnish',
      'enamel',
      'spray paint',
      'wall paint',
      'oil paint',
    ],
    _Match(
      category: 'hazardous',
      binColor: 'red',
      binLabel: 'Hazardous Waste',
      recyclable: false,
      confidence: 'high',
      reason:
          'Paints and solvents contain chemicals harmful to the environment.',
      safetyNotes:
          'Never pour paint down the drain. Let latex paint dry before disposal.',
      specialFacility: true,
      preparationSteps: [
        'Seal container tightly',
        'Label the contents',
        'Take to hazardous waste facility',
      ],
    ),
  ),

  _Entry(
    [
      'medicine',
      'tablet',
      'pill',
      'capsule',
      'syrup',
      'expired drug',
      'pharmacy',
      'antibiotic',
      'paracetamol',
      'injection',
      'vaccine vial',
      'ointment',
      'cream tube',
    ],
    _Match(
      category: 'hazardous',
      binColor: 'red',
      binLabel: 'Hazardous Waste',
      recyclable: false,
      confidence: 'high',
      reason: 'Expired medicines are hazardous pharmaceutical waste.',
      safetyNotes:
          'Do not flush medicines down the toilet. Take to a pharmacy for safe disposal.',
      specialFacility: true,
      preparationSteps: [
        'Keep in original packaging',
        'Remove personal details',
        'Drop at nearest pharmacy',
      ],
    ),
  ),

  _Entry(
    [
      'insecticide',
      'pesticide',
      'herbicide',
      'fungicide',
      'rat poison',
      'mosquito repellent',
      'rodenticide',
      'chemical spray',
    ],
    _Match(
      category: 'hazardous',
      binColor: 'red',
      binLabel: 'Hazardous Waste',
      recyclable: false,
      confidence: 'high',
      reason: 'Pesticides and insecticides are toxic chemical waste.',
      safetyNotes: 'Wear gloves when handling. Never mix with other waste.',
      specialFacility: true,
      preparationSteps: [
        'Keep sealed',
        'Do not empty container',
        'Take to hazardous waste facility',
      ],
    ),
  ),

  _Entry(
    [
      'cleaner',
      'bleach',
      'acid',
      'solvent',
      'detergent pack',
      'toilet cleaner',
      'floor cleaner',
      'drain cleaner',
      'ammonia',
      'disinfectant',
    ],
    _Match(
      category: 'hazardous',
      binColor: 'red',
      binLabel: 'Hazardous Waste',
      recyclable: false,
      confidence: 'high',
      reason: 'Cleaning chemicals are hazardous and need special disposal.',
      safetyNotes: 'Do not mix different cleaners — toxic gases may form.',
      specialFacility: true,
      preparationSteps: [
        'Keep in original bottle',
        'Seal tightly',
        'Take to collection centre',
      ],
    ),
  ),

  _Entry(
    [
      'cfl bulb',
      'tubelight',
      'fluorescent',
      'mercury bulb',
      'uv bulb',
      'hpsv bulb',
      'sodium vapour',
    ],
    _Match(
      category: 'hazardous',
      binColor: 'red',
      binLabel: 'Hazardous Waste',
      recyclable: false,
      confidence: 'high',
      reason: 'CFL and fluorescent bulbs contain mercury vapor.',
      safetyNotes:
          'If broken, ventilate area and avoid contact. Use a damp cloth to collect fragments.',
      specialFacility: true,
      preparationSteps: [
        'Wrap in newspaper',
        'Handle carefully to avoid breakage',
        'Take to e-waste collection centre',
      ],
    ),
  ),

  _Entry(
    [
      'mobile phone',
      'smartphone',
      'cellphone',
      'phone charger',
      'mobile charger',
      'charger',
      'phone battery',
    ],
    _Match(
      category: 'e_waste',
      binColor: 'red',
      binLabel: 'E-Waste',
      recyclable: true,
      confidence: 'high',
      reason:
          'Mobile phones contain precious metals and toxic components. Recycle properly.',
      preparationSteps: [
        'Remove SIM card and memory card',
        'Factory reset',
        'Take to e-waste recycler',
      ],
    ),
  ),

  _Entry(
    [
      'laptop',
      'notebook computer',
      'charger cable',
      'laptop charger',
      'power adapter',
    ],
    _Match(
      category: 'e_waste',
      binColor: 'red',
      binLabel: 'E-Waste',
      recyclable: true,
      reason:
          'Laptops are valuable e-waste with recoverable metals and components.',
      preparationSteps: [
        'Backup and wipe data',
        'Remove battery if possible',
        'Take to certified e-waste recycler',
      ],
    ),
  ),

  _Entry(
    [
      'tv',
      'television',
      'led tv',
      'lcd tv',
      'monitor',
      'computer screen',
      'display',
    ],
    _Match(
      category: 'e_waste',
      binColor: 'red',
      binLabel: 'E-Waste',
      recyclable: true,
      reason:
          'TVs and monitors contain hazardous materials. Must be recycled at e-waste facilities.',
      specialFacility: true,
      preparationSteps: [
        'Do not break the screen',
        'Keep upright during transport',
        'Take to e-waste collection centre',
      ],
    ),
  ),

  _Entry(
    [
      'washing machine',
      'refrigerator',
      'fridge',
      'ac',
      'air conditioner',
      'microwave',
      'oven',
      'toaster',
      'mixer',
      'grinder',
      'fan',
      'cooler',
      'geyser',
      'water heater',
      'iron',
      'kettle',
      'induction',
      'stove',
      'chimney',
    ],
    _Match(
      category: 'e_waste',
      binColor: 'red',
      binLabel: 'E-Waste',
      recyclable: true,
      reason:
          'Home appliances are e-waste with recoverable metals and refrigerants.',
      specialFacility: true,
      preparationSteps: [
        'Disconnect and drain',
        'Remove food items from fridge',
        'Take to e-waste recycler',
      ],
    ),
  ),

  _Entry(
    [
      'computer',
      'cpu',
      'desktop',
      'keyboard',
      'mouse',
      'hard drive',
      'printer',
      'scanner',
      'router',
      'modem',
      'speaker',
      'headphone',
      'earphone',
      'earbud',
      'cable',
      'wire',
      'usb',
      'sd card',
      'pen drive',
      'memory card',
      'harddisk',
      'ssd',
    ],
    _Match(
      category: 'e_waste',
      binColor: 'red',
      binLabel: 'E-Waste',
      recyclable: true,
      reason: 'Computer peripherals and accessories are e-waste.',
      preparationSteps: [
        'Wipe personal data from storage devices',
        'Coil cables neatly',
        'Take to e-waste centre',
      ],
    ),
  ),

  _Entry(
    [
      'sanitary pad',
      'napkin',
      'tampon',
      'menstrual',
      'diaper',
      'nappy',
      'baby diaper',
      'incontinence pad',
    ],
    _Match(
      category: 'sanitary',
      binColor: 'black',
      binLabel: 'Sanitary Waste',
      recyclable: false,
      reason:
          'Sanitary waste is bio-hazardous. Wrap securely before discarding.',
      safetyNotes:
          'Always wrap in newspaper or the wrapper provided. Do not flush.',
      preparationSteps: [
        'Wrap in paper or original wrapper',
        'Dispose in black bin',
      ],
    ),
  ),

  _Entry(
    [
      'bandage',
      'cotton',
      'gauze',
      'mask',
      'surgical',
      'glove',
      'needle',
      'syringe',
      'medical waste',
      'biohazard',
      'tissue with blood',
    ],
    _Match(
      category: 'sanitary',
      binColor: 'black',
      binLabel: 'Sanitary Waste',
      recyclable: false,
      reason: 'Medical waste is potentially infectious. Handle with care.',
      safetyNotes:
          'Use gloves to handle. Needles must go in a puncture-proof container.',
      specialFacility: true,
      preparationSteps: [
        'Double-bag in sealed plastic',
        'Label as medical waste',
        'Hand over to healthcare facility',
      ],
    ),
  ),

  _Entry(
    [
      'tissue paper',
      'used tissue',
      'napkin paper',
      'paper towel',
      'kitchen roll',
      'serviette',
      'toilet paper',
      'wet wipe',
      'baby wipe',
    ],
    _Match(
      category: 'non_recyclable',
      binColor: 'grey',
      binLabel: 'Non-Recyclable Reject',
      recyclable: false,
      reason: 'Used tissues and wipes cannot be recycled due to contamination.',
      preparationSteps: ['Dispose in general waste bin'],
    ),
  ),

  _Entry(
    [
      'thermocol',
      'thermocole',
      'styrofoam',
      'polystyrene',
      'foam packaging',
      'foam tray',
      'cups',
      'foam cup',
    ],
    _Match(
      category: 'non_recyclable',
      binColor: 'grey',
      binLabel: 'Non-Recyclable Reject',
      recyclable: false,
      reason:
          'Thermocol cannot be recycled economically. Dispose in general waste.',
      preparationSteps: ['Break into smaller pieces', 'Dispose in grey bin'],
    ),
  ),

  _Entry(
    ['cigarette butt', 'cigarette', 'tobacco', 'beedi', 'cigar', 'ash'],
    _Match(
      category: 'non_recyclable',
      binColor: 'grey',
      binLabel: 'Non-Recyclable Reject',
      recyclable: false,
      reason:
          'Cigarette butts contain plastic filters and toxins — non-recyclable.',
      safetyNotes: 'Ensure fully extinguished before disposal.',
      preparationSteps: ['Stub out completely', 'Dispose in general waste'],
    ),
  ),

  _Entry(
    [
      'broken glass',
      'mirror',
      'window glass',
      'windshield',
      'ceramic',
      'plate',
      'cup',
      'bowl',
      'pottery',
      'china',
      'crockery',
      'glassware',
      'broken plate',
    ],
    _Match(
      category: 'construction',
      binColor: 'grey',
      binLabel: 'C&D Waste',
      recyclable: false,
      reason:
          'Ceramics, mirrors, and broken household glass are not recyclable with bottle glass.',
      safetyNotes: 'Wrap sharp edges in newspaper before disposal.',
      preparationSteps: [
        'Wrap in thick paper',
        'Label as sharp',
        'Dispose in C&D bin',
      ],
    ),
  ),

  _Entry(
    [
      'concrete',
      'brick',
      'cement',
      'mortar',
      'sand',
      'gravel',
      'stone',
      'tile',
      'granite',
      'marble',
      'slab',
    ],
    _Match(
      category: 'construction',
      binColor: 'grey',
      binLabel: 'C&D Waste',
      recyclable: false,
      reason:
          'Construction debris needs separate collection. Can be crushed and reused.',
      specialFacility: true,
      preparationSteps: [
        'Separate from organic waste',
        'Load in sturdy bags',
        'Arrange C&D pickup',
      ],
    ),
  ),

  _Entry(
    [
      'wood',
      'timber',
      'plywood',
      'mdf',
      'particle board',
      'sawdust',
      'furniture',
      'wooden plank',
      'door',
      'window frame',
    ],
    _Match(
      category: 'construction',
      binColor: 'grey',
      binLabel: 'C&D Waste',
      recyclable: true,
      reason:
          'Untreated wood can be recycled into particle board or used as fuel.',
      preparationSteps: [
        'Remove nails and screws',
        'Separate treated from untreated',
        'Reuse if possible',
      ],
    ),
  ),

  _Entry(
    [
      'paint brush',
      'roller',
      'sandpaper',
      'masking tape',
      'glue tube',
      'sealant',
      'silicone tube',
    ],
    _Match(
      category: 'construction',
      binColor: 'grey',
      binLabel: 'C&D Waste',
      recyclable: false,
      reason: 'Construction tools and materials are general renovation waste.',
      preparationSteps: ['Clean reusable tools', 'Dispose of used consumables'],
    ),
  ),

  _Entry(
    [
      'food wrapper',
      'chocolate wrapper',
      'biscuit wrapper',
      'snack pack',
      'chips packet',
      'instant noodle pack',
      'candy wrapper',
      'confectionary',
    ],
    _Match(
      category: 'non_recyclable',
      binColor: 'grey',
      binLabel: 'Non-Recyclable Reject',
      recyclable: false,
      reason:
          'Multi-layered food wrappers cannot be recycled economically in India.',
      preparationSteps: ['Empty food residue', 'Dispose in grey bin'],
    ),
  ),

  _Entry(
    [
      'laminated paper',
      'plastic coated paper',
      'milk carton',
      'juice box',
      'tetra pack',
      'tetrapak',
    ],
    _Match(
      category: 'dry_waste',
      binColor: 'blue',
      binLabel: 'Dry Recyclable',
      recyclable: true,
      reason: 'Tetra Pak containers can be recycled at specialized facilities.',
      specialFacility: true,
      preparationSteps: [
        'Rinse clean',
        'Cut open to dry',
        'Flatten and collect',
      ],
    ),
  ),

  _Entry(
    [
      'toothbrush',
      'toothpaste tube',
      'dental floss',
      'soap wrapper',
      'razor',
      'razor blade',
      'shaving razor',
      'deodorant',
      'perfume bottle',
    ],
    _Match(
      category: 'non_recyclable',
      binColor: 'grey',
      binLabel: 'Non-Recyclable Reject',
      recyclable: false,
      reason:
          'Personal care packaging is typically non-recyclable mixed material.',
      preparationSteps: ['Empty contents', 'Dispose in grey bin'],
    ),
  ),

  _Entry(
    [
      'copper',
      'brass',
      'bronze',
      'gold',
      'silver',
      'jewellery',
      'ornament',
      'metal scrap',
      'iron',
      'metal rod',
      'pipe',
      'metal sheet',
    ],
    _Match(
      category: 'dry_waste',
      binColor: 'blue',
      binLabel: 'Dry Recyclable',
      recyclable: true,
      reason:
          'Metals are among the most valuable recyclables. Sell to a kabadiwala.',
      preparationSteps: [
        'Separate by type',
        'Clean off dirt',
        'Weigh and sell',
      ],
    ),
  ),

  _Entry(
    [
      'coconut husk',
      'coir',
      'coconut fiber',
      'jute',
      'gunny bag',
      'hemp',
      'natural fiber',
    ],
    _Match(
      category: 'wet_waste',
      binColor: 'green',
      binLabel: 'Wet Waste',
      recyclable: true,
      reason: 'Natural fibers are compostable and biodegradable.',
      preparationSteps: ['Cut into small pieces', 'Add to compost pile'],
    ),
  ),

  _Entry(
    [
      'oil',
      'cooking oil',
      'used oil',
      'motor oil',
      'engine oil',
      'grease',
      'ghee',
      'butter',
    ],
    _Match(
      category: 'hazardous',
      binColor: 'red',
      binLabel: 'Hazardous Waste',
      recyclable: false,
      reason: 'Used cooking oil and motor oil must not go down the drain.',
      safetyNotes:
          'Collect in sealed container. 1L of oil can contaminate 1M litres of water.',
      specialFacility: true,
      preparationSteps: [
        'Cool completely',
        'Pour into sealed bottle',
        'Take to collection centre',
      ],
    ),
  ),

  _Entry(
    ['light bulb', 'led bulb', 'incandescent', 'halogen', 'lamp'],
    _Match(
      category: 'dry_waste',
      binColor: 'blue',
      binLabel: 'Dry Recyclable',
      recyclable: true,
      reason: 'LED bulbs are recyclable. Regular bulbs go in general waste.',
      preparationSteps: ['Let cool before handling', 'Wrap in paper'],
    ),
  ),

  _Entry(
    [
      'pen',
      'pencil',
      'marker',
      'highlighter',
      'crayon',
      'stationery',
      'eraser',
      'sharpener',
      'scale',
      'ruler',
    ],
    _Match(
      category: 'non_recyclable',
      binColor: 'grey',
      binLabel: 'Non-Recyclable Reject',
      recyclable: false,
      reason: 'Small stationery items are mixed materials and not recyclable.',
      preparationSteps: ['Dispose in general waste'],
    ),
  ),

  _Entry(
    [
      'broom',
      'mop',
      'dustbin',
      'bucket',
      'mug',
      'tub',
      'tray',
      'hanger',
      'plastic hanger',
    ],
    _Match(
      category: 'dry_waste',
      binColor: 'blue',
      binLabel: 'Dry Recyclable',
      recyclable: true,
      reason: 'Hard plastic household items can be recycled or reused.',
      preparationSteps: ['Clean thoroughly', 'Disassemble if multi-material'],
    ),
  ),

  _Entry(
    [
      'pet waste',
      'dog poop',
      'cat litter',
      'animal waste',
      'bird dropping',
      'cow dung',
      'goat droppings',
    ],
    _Match(
      category: 'wet_waste',
      binColor: 'green',
      binLabel: 'Wet Waste',
      recyclable: false,
      reason:
          'Animal waste is biodegradable but should be composted separately.',
      safetyNotes:
          'Wash hands after handling. Do not use in edible plant compost.',
      preparationSteps: [
        'Collect in biodegradable bag',
        'Add to dedicated compost pile',
      ],
    ),
  ),
];
