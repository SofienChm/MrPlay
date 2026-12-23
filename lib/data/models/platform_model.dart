class PlatformModel {
  /// Stable key for catalog platforms (Remote Config / saved choices).
  /// Empty for custom bookmarks.
  final String id;
  final String name;
  final String url;
  final String icon;
  final String category;
  final String subtitle;
  final dynamic color;

  const PlatformModel({
    this.id = '',
    required this.name,
    required this.url,
    required this.icon,
    required this.category,
    this.subtitle = '',
    this.color,
  });
}
