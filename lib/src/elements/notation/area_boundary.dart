/// Marks where a Gregorio area starts or ends on a notation.
class AreaBoundary {
  const AreaBoundary({this.start, this.end});

  /// Whether this notation is the first in the area.
  final bool? start;

  /// Whether this notation is the last in the area.
  final bool? end;
}
