import 'package:flutter/foundation.dart' show listEquals;

/// A value-based snapshot of paragraph inputs.
class TextMeasurementKey {
  TextMeasurementKey(this.values);

  final List<Object?> values;

  @override
  bool operator ==(Object other) =>
      other is TextMeasurementKey && listEquals(values, other.values);

  @override
  int get hashCode => Object.hashAll(values);
}
