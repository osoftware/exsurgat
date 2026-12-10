/// Describes which part of a lyric may protrude past the right margin.
class LyricProtrusion {
  const LyricProtrusion({this.factor, required this.textIndex});

  /// The protrusion factor, or `null` to use Gregorio's default.
  final double? factor;

  /// The index in the rendered lyric text where protrusion begins.
  final int textIndex;
}
