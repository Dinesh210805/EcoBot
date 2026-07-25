import 'package:ecobot_app/models/waste_classification.dart';

abstract class Classifier {
  Future<WasteClassification?> classify(String itemName);
  bool get isAvailable;
  String get sourceName;
}
