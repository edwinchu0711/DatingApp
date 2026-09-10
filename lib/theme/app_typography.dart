/// Shared logical font sizes. System accessibility scaling remains untouched.
abstract final class AppFontSize {
  static const double large = 18;
  static const double medium = 15;
  static const double small = 12;

  static double resolve(double? value) => value == null
      ? medium
      : value >= large
      ? large
      : value <= 12.5
      ? small
      : medium;
}
