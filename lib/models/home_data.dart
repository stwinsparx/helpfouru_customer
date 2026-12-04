class HomeImage {
  const HomeImage({required this.id, required this.image, this.redirectUrl});

  final int id;
  final String image;
  final String? redirectUrl;

  factory HomeImage.fromJson(Map<String, dynamic> json) => HomeImage(
    id: json['id'] as int,
    image: json['image'] as String,
    redirectUrl: json['redirect_url'] as String?,
  );
}

class HomeData {
  const HomeData({
    required this.homeSliders,
    required this.homeBanner,
    required this.gallery,
    this.homeBanners = const [],
  });

  final List<HomeImage> homeSliders;
  final HomeImage? homeBanner;
  final List<HomeImage> gallery;

  /// Multiple banners for the slider above Popular Services, from a
  /// `homeBanners` list when the API sends one.
  final List<HomeImage> homeBanners;

  /// Slides for the Popular Services banner: `homeBanners` if present,
  /// otherwise the single `homeBanner`.
  List<HomeImage> get banners {
    if (homeBanners.isNotEmpty) return homeBanners;
    return homeBanner == null ? const [] : [homeBanner!];
  }

  factory HomeData.fromJson(Map<String, dynamic> json) => HomeData(
    homeSliders: (json['homeSliders'] as List<dynamic>? ?? [])
        .map((e) => HomeImage.fromJson(e as Map<String, dynamic>))
        .toList(),
    homeBanner: json['homeBanner'] != null
        ? HomeImage.fromJson(json['homeBanner'] as Map<String, dynamic>)
        : null,
    gallery: (json['gallery'] as List<dynamic>? ?? [])
        .map((e) => HomeImage.fromJson(e as Map<String, dynamic>))
        .toList(),
    homeBanners: (json['homeBanners'] as List<dynamic>? ?? [])
        .map((e) => HomeImage.fromJson(e as Map<String, dynamic>))
        .toList(),
  );
}
