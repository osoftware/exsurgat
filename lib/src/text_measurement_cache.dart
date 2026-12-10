import 'core.dart';
import 'text_measurement_key.dart';

/// Cached measurement results for one rendering context.
class TextMeasurementCache {
  int? fontGeneration;
  final Map<TextMeasurementKey, Rect> bounds = {};

  /// Removes all cached measurements.
  void clear() {
    bounds.clear();
    fontGeneration = null;
  }
}
