/// How the segments of a [YgStackedBar] are set next to each other.
enum YgStackedBarVariant {
  /// The segments follow each other without space in between, each exactly
  /// as wide as its share of the maximum.
  ///
  /// For values that build on each other, like what was used so far and
  /// what is expected on top of it.
  continuous,

  /// The segments are set apart by a small gap, and none of them is drawn
  /// narrower than a few pixels, so every one of them can be told from the
  /// others.
  ///
  /// For the parts a whole is split into, like the categories of a total.
  separated,
}
