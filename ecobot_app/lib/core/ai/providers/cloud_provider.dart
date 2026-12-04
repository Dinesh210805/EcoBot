import 'dart:io';
import 'package:ecobot_app/models/waste_classification.dart';

abstract class CloudProvider {
  String get name;
  bool get isAvailable;
  Future<WasteClassification?> classify(String itemName);
  Future<WasteClassification?> classifyImage(File imageFile);
  Future<List<String>> fetchModels();
}
