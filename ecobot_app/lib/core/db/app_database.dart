import 'dart:io';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:flutter/services.dart';
import 'package:ecobot_app/core/geo/haversine.dart';

class AppDatabase {
  static Database? _database;
  static bool _initialized = false;

  static Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  static Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'ecobot.db');

    if (!await databaseExists(path)) {
      await _copyDatabase(path);
    }

    return await openDatabase(
      path,
      version: 2,
      readOnly: false,
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            'CREATE TABLE IF NOT EXISTS complaints (id TEXT PRIMARY KEY, description TEXT NOT NULL, image_path TEXT, latitude REAL, longitude REAL, address TEXT, status TEXT DEFAULT \'pending\', category TEXT DEFAULT \'missed_pickup\', created_at TEXT NOT NULL, resolved_at TEXT, resolution TEXT)',
          );
          await db.execute(
            'CREATE TABLE IF NOT EXISTS gamification (total_classifications INTEGER DEFAULT 0, on_device_classifications INTEGER DEFAULT 0, streak_days INTEGER DEFAULT 0, best_streak INTEGER DEFAULT 0, trees_grown INTEGER DEFAULT 0, organisms_saved INTEGER DEFAULT 0, total_co2_saved REAL DEFAULT 0, challenges_completed INTEGER DEFAULT 0, last_active_date TEXT, completed_challenge_ids TEXT DEFAULT \'\')',
          );
          await db.execute(
            'CREATE TABLE IF NOT EXISTS collection_schedule (id INTEGER PRIMARY KEY AUTOINCREMENT, ward_name TEXT NOT NULL, day_of_week TEXT NOT NULL, category TEXT NOT NULL, start_time TEXT, end_time TEXT, notes TEXT)',
          );
        }
      },
    );
  }

  static Future<void> _copyDatabase(String path) async {
    try {
      final data = await rootBundle.load('assets/data/ecobot.db');
      final bytes = data.buffer.asUint8List();
      await File(path).writeAsBytes(bytes, flush: true);
      _initialized = true;
    } catch (e) {
      await _createEmptyDatabase(path);
    }
  }

  static Future<void> _createEmptyDatabase(String path) async {
    await openDatabase(
      path,
      version: 2,
      onCreate: (db, version) async {
        await db.execute('''
        CREATE TABLE waste_items (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          category TEXT NOT NULL,
          bin_color TEXT NOT NULL,
          bin_label TEXT NOT NULL,
          recyclable INTEGER DEFAULT 0,
          hazardous INTEGER DEFAULT 0,
          special_facility_required INTEGER DEFAULT 0,
          aliases TEXT,
          preparation_steps TEXT
        )
      ''');
        await db.execute('''
        CREATE TABLE facilities (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          address TEXT NOT NULL,
          city TEXT,
          pin_code TEXT,
          phone TEXT,
          latitude REAL,
          longitude REAL,
          accepted_categories TEXT,
          verified INTEGER DEFAULT 0
        )
      ''');
        await db.execute('''
        CREATE TABLE history (
          id TEXT PRIMARY KEY,
          item_name TEXT NOT NULL,
          category TEXT NOT NULL,
          bin_color TEXT NOT NULL,
          bin_label TEXT NOT NULL,
          recyclable INTEGER,
          confidence TEXT,
          reason TEXT,
          preparation_steps TEXT,
          safety_notes TEXT,
          special_facility_required INTEGER,
          source TEXT,
          timestamp TEXT NOT NULL
        )
      ''');
        await db.execute('''
        CREATE TABLE IF NOT EXISTS complaints (
          id TEXT PRIMARY KEY,
          description TEXT NOT NULL,
          image_path TEXT,
          latitude REAL,
          longitude REAL,
          address TEXT,
          status TEXT DEFAULT 'pending',
          category TEXT DEFAULT 'missed_pickup',
          created_at TEXT NOT NULL,
          resolved_at TEXT,
          resolution TEXT
        )
      ''');
        await db.execute('''
        CREATE TABLE IF NOT EXISTS gamification (
          total_classifications INTEGER DEFAULT 0,
          on_device_classifications INTEGER DEFAULT 0,
          streak_days INTEGER DEFAULT 0,
          best_streak INTEGER DEFAULT 0,
          trees_grown INTEGER DEFAULT 0,
          organisms_saved INTEGER DEFAULT 0,
          total_co2_saved REAL DEFAULT 0,
          challenges_completed INTEGER DEFAULT 0,
          last_active_date TEXT,
          completed_challenge_ids TEXT DEFAULT ''
        )
      ''');
        await db.execute('''
        CREATE TABLE IF NOT EXISTS collection_schedule (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          ward_name TEXT NOT NULL,
          day_of_week TEXT NOT NULL,
          category TEXT NOT NULL,
          start_time TEXT,
          end_time TEXT,
          notes TEXT
        )
      ''');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            'CREATE TABLE IF NOT EXISTS complaints (id TEXT PRIMARY KEY, description TEXT NOT NULL, image_path TEXT, latitude REAL, longitude REAL, address TEXT, status TEXT DEFAULT \'pending\', category TEXT DEFAULT \'missed_pickup\', created_at TEXT NOT NULL, resolved_at TEXT, resolution TEXT)',
          );
          await db.execute(
            'CREATE TABLE IF NOT EXISTS gamification (total_classifications INTEGER DEFAULT 0, on_device_classifications INTEGER DEFAULT 0, streak_days INTEGER DEFAULT 0, best_streak INTEGER DEFAULT 0, trees_grown INTEGER DEFAULT 0, organisms_saved INTEGER DEFAULT 0, total_co2_saved REAL DEFAULT 0, challenges_completed INTEGER DEFAULT 0, last_active_date TEXT, completed_challenge_ids TEXT DEFAULT \'\')',
          );
          await db.execute(
            'CREATE TABLE IF NOT EXISTS collection_schedule (id INTEGER PRIMARY KEY AUTOINCREMENT, ward_name TEXT NOT NULL, day_of_week TEXT NOT NULL, category TEXT NOT NULL, start_time TEXT, end_time TEXT, notes TEXT)',
          );
        }
      },
    );
    _initialized = true;
  }

  static Future<void> seedFromAssets() async {
    if (_initialized) return;
    final db = await database;
    final itemCount = Sqflite.firstIntValue(
      await db.rawQuery('SELECT COUNT(*) FROM waste_items'),
    );
    if (itemCount != null && itemCount > 0) return;

    await _seedWasteItems(db);
    await _seedFacilities(db);
  }

  static Future<void> _seedWasteItems(Database db) async {
    final items = [
      {
        'name': 'Plastic Bottle',
        'category': 'dry_waste',
        'bin_color': 'blue',
        'bin_label': 'Dry Recyclable',
        'recyclable': 1,
        'hazardous': 0,
        'special_facility_required': 0,
        'aliases': 'water bottle,pet bottle,plastic bottle',
        'preparation_steps': 'Rinse the bottle|Remove cap|Crush to save space',
      },
      {
        'name': 'Newspaper',
        'category': 'dry_waste',
        'bin_color': 'blue',
        'bin_label': 'Dry Recyclable',
        'recyclable': 1,
        'hazardous': 0,
        'special_facility_required': 0,
        'aliases': 'paper,newsprint,akhabar',
        'preparation_steps': 'Keep dry|Tie in a bundle',
      },
      {
        'name': 'Apple Core',
        'category': 'wet_waste',
        'bin_color': 'green',
        'bin_label': 'Wet Waste',
        'recyclable': 0,
        'hazardous': 0,
        'special_facility_required': 0,
        'aliases': 'fruit waste,food waste,organic waste',
        'preparation_steps': 'Place directly in green bin',
      },
      {
        'name': 'Battery',
        'category': 'hazardous',
        'bin_color': 'red',
        'bin_label': 'Hazardous Waste',
        'recyclable': 0,
        'hazardous': 1,
        'special_facility_required': 1,
        'aliases': 'cell,aa battery,aaa battery,button cell',
        'preparation_steps':
            'Do not crush|Place in a plastic bag|Take to hazardous waste collection',
      },
      {
        'name': 'Old Phone',
        'category': 'e_waste',
        'bin_color': 'red',
        'bin_label': 'E-Waste',
        'recyclable': 1,
        'hazardous': 0,
        'special_facility_required': 1,
        'aliases': 'mobile phone,smartphone,cell phone,old mobile',
        'preparation_steps':
            'Factory reset|Remove SIM card|Remove battery if possible',
      },
      {
        'name': 'Sanitary Pad',
        'category': 'sanitary',
        'bin_color': 'black',
        'bin_label': 'Sanitary Waste',
        'recyclable': 0,
        'hazardous': 0,
        'special_facility_required': 0,
        'aliases': 'pad,menstrual pad,napkin',
        'preparation_steps': 'Wrap in newspaper|Dispose in black bin',
      },
      {
        'name': 'Construction Rubble',
        'category': 'construction',
        'bin_color': 'grey',
        'bin_label': 'C&D Waste',
        'recyclable': 0,
        'hazardous': 0,
        'special_facility_required': 1,
        'aliases': 'rubble,bricks,cement,tiles,debris',
        'preparation_steps':
            'Segregate from household waste|Contact municipality for C&D pickup',
      },
      {
        'name': 'Chip Packet',
        'category': 'non_recyclable',
        'bin_color': 'grey',
        'bin_label': 'Non-Recyclable',
        'recyclable': 0,
        'hazardous': 0,
        'special_facility_required': 0,
        'aliases': 'plastic wrapper,foil packet,multilayer packaging',
        'preparation_steps': 'Place in grey bin',
      },
      {
        'name': 'Glass Bottle',
        'category': 'dry_waste',
        'bin_color': 'blue',
        'bin_label': 'Dry Recyclable',
        'recyclable': 1,
        'hazardous': 0,
        'special_facility_required': 0,
        'aliases': 'bottle,glass jar,breakable',
        'preparation_steps':
            'Rinse thoroughly|Do not break|Separate metal caps',
      },
      {
        'name': 'Egg Shell',
        'category': 'wet_waste',
        'bin_color': 'green',
        'bin_label': 'Wet Waste',
        'recyclable': 0,
        'hazardous': 0,
        'special_facility_required': 0,
        'aliases': 'egg waste,eggshell',
        'preparation_steps': 'Place directly in green bin|Great for composting',
      },
      {
        'name': 'Medicine Strip',
        'category': 'hazardous',
        'bin_color': 'red',
        'bin_label': 'Hazardous Waste',
        'recyclable': 0,
        'hazardous': 1,
        'special_facility_required': 1,
        'aliases': 'expired medicine,tablet strip,pills',
        'preparation_steps':
            'Do not flush|Take to pharmacy or hazardous waste collection',
      },
      {
        'name': 'Cardboard Box',
        'category': 'dry_waste',
        'bin_color': 'blue',
        'bin_label': 'Dry Recyclable',
        'recyclable': 1,
        'hazardous': 0,
        'special_facility_required': 0,
        'aliases': 'carton,amazon box,delivery box,kadak',
        'preparation_steps': 'Flatten the box|Remove tape and labels|Keep dry',
      },
      {
        'name': 'Coconut Shell',
        'category': 'wet_waste',
        'bin_color': 'green',
        'bin_label': 'Wet Waste',
        'recyclable': 0,
        'hazardous': 0,
        'special_facility_required': 0,
        'aliases': 'nariyal,dry coconut',
        'preparation_steps': 'Place in green bin|Great for composting',
      },
      {
        'name': 'Steel Utensil',
        'category': 'dry_waste',
        'bin_color': 'blue',
        'bin_label': 'Dry Recyclable',
        'recyclable': 1,
        'hazardous': 0,
        'special_facility_required': 0,
        'aliases': 'bartan,katori,thali,steel plate',
        'preparation_steps':
            'Clean the item|Sell to kabadiwala|High scrap value',
      },
      {
        'name': 'Diaper',
        'category': 'sanitary',
        'bin_color': 'black',
        'bin_label': 'Sanitary Waste',
        'recyclable': 0,
        'hazardous': 0,
        'special_facility_required': 0,
        'aliases': 'nappy,baby diaper',
        'preparation_steps': 'Roll and seal|Dispose in black bin',
      },
    ];

    for (final item in items) {
      await db.insert('waste_items', item);
    }
  }

  static Future<void> _seedFacilities(Database db) async {
    final facilities = [
      {
        'name': 'BBMP Dry Waste Collection Center - Koramangala',
        'address': '4th Block, Koramangala',
        'city': 'Bangalore',
        'pin_code': '560034',
        'latitude': 12.9352,
        'longitude': 77.6245,
        'accepted_categories': 'dry_waste,e_waste',
        'verified': 1,
      },
      {
        'name': 'Kabadiwala - Indiranagar',
        'address': '100 Feet Road, Indiranagar',
        'city': 'Bangalore',
        'pin_code': '560038',
        'latitude': 12.9784,
        'longitude': '77.6408',
        'accepted_categories': 'dry_waste',
        'verified': 1,
      },
      {
        'name': 'E-Waste Recycler - Whitefield',
        'address': 'ITPL Main Road, Whitefield',
        'city': 'Bangalore',
        'pin_code': '560066',
        'latitude': 12.9698,
        'longitude': 77.7500,
        'accepted_categories': 'e_waste',
        'verified': 1,
      },
      {
        'name': 'Hazardous Waste Collection - HSR Layout',
        'address': '27th Main, HSR Layout',
        'city': 'Bangalore',
        'pin_code': '560102',
        'latitude': 12.9116,
        'longitude': 77.6389,
        'accepted_categories': 'hazardous',
        'verified': 1,
      },
    ];

    for (final f in facilities) {
      await db.insert('facilities', f);
    }
  }

  static Future<List<Map<String, dynamic>>> getAllWasteItems() async {
    final db = await database;
    return await db.query('waste_items');
  }

  static Future<List<Map<String, dynamic>>> searchWasteItems(
    String query,
  ) async {
    final db = await database;
    return await db.query(
      'waste_items',
      where: 'name LIKE ? OR aliases LIKE ?',
      whereArgs: ['%$query%', '%$query%'],
    );
  }

  static Future<List<Map<String, dynamic>>> getNearbyFacilities(
    double latitude,
    double longitude, {
    String? category,
    int limit = 10,
  }) async {
    final db = await database;
    String? where;
    List<dynamic>? whereArgs;

    if (category != null && category.isNotEmpty) {
      where = 'accepted_categories LIKE ?';
      whereArgs = ['%$category%'];
    }

    final results = await db.query(
      'facilities',
      where: where,
      whereArgs: whereArgs,
    );

    final withDistance = results.map((f) {
      final lat = f['latitude'] as double? ?? 0.0;
      final lon = f['longitude'] as double? ?? 0.0;
      final dist = haversineDistance(latitude, longitude, lat, lon);
      return {...f, 'distance_km': dist};
    }).toList();

    withDistance.sort(
      (a, b) =>
          (a['distance_km'] as double).compareTo(b['distance_km'] as double),
    );

    return withDistance.take(limit).toList();
  }
}
