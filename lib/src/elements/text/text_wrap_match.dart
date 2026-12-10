class TextWrapMatch {
  TextWrapMatch(this.start, this.text, {this.forced = false});

  final int start;
  final String text;
  bool forced;
}
