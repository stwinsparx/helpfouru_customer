import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../widgets/skeleton.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../core/services/api_service.dart';
import '../l10n/app_localizations.dart';
import '../models/service_category.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// A single row of [ServiceSearchScreen]'s combined results — either a
/// top-level category or a sub-category, mirroring [PopularService] but
/// normalized from either source list (see [ServiceSearchScreen]'s own
/// doc) so the screen only has one shape to render and filter.
class SearchableService {
  const SearchableService({
    required this.id,
    required this.name,
    this.parentId,
    this.parentName,
    this.image,
  });

  final int id;
  final String name;

  /// `null` for a top-level category; the owning category's id for a
  /// sub-category — same meaning as [PopularService.parentId].
  final int? parentId;

  /// The owning category's name, when [parentId] is set — shown as a
  /// muted subtitle so a sub-category result still reads clearly (e.g.
  /// "AC Installation" under "AC Repair & Service").
  final String? parentName;
  final String? image;

  bool get isTopLevel => parentId == null;
}

/// Full-screen search across every category and sub-category — [categories]
/// (`GET /customer/services`, already loaded on Home) plus every one of
/// those categories' own sub-categories, fetched here via
/// `GET /customer/services/:categoryId/providers` (the only endpoint that
/// returns sub-categories at all — there's no single call for a full
/// category+subcategory tree, so this fires one request per category, in
/// parallel, right when the screen opens). [popularServices] (`GET
/// /customer/services/popular`, whose rows are each either a category or a
/// sub-category, see [PopularService]) is merged in too, purely so a
/// popular entry's own curated image is preferred over the plain one a
/// per-category fetch returns, when both describe the same sub-category.
///
/// Searching itself is entirely client-side once this fetch resolves,
/// matching everywhere the query is a substring of the name. Tapping a
/// result runs the exact same category/sub-category → filter → providers
/// flow as an Explore Services or Popular Services tile, via
/// [onSelectCategory] / [onSelectPopularService].
class ServiceSearchScreen extends StatefulWidget {
  const ServiceSearchScreen({
    super.key,
    required this.categories,
    required this.popularServices,
    required this.onSelectCategory,
    required this.onSelectPopularService,
  });

  final List<ServiceCategory> categories;
  final List<PopularService> popularServices;
  final void Function(ServiceCategory category) onSelectCategory;
  final void Function(PopularService service) onSelectPopularService;

  @override
  State<ServiceSearchScreen> createState() => _ServiceSearchScreenState();
}

class _ServiceSearchScreenState extends State<ServiceSearchScreen> {
  final _apiService = ApiService();
  final _searchController = TextEditingController();
  String _query = '';

  bool _isLoadingSubCategories = true;
  List<SearchableService> _all = const [];

  @override
  void initState() {
    super.initState();
    // Seeded immediately with what Home already has (categories + the
    // curated popular list), so a query typed before the per-category
    // fetch below resolves still finds *something* rather than an empty
    // list the whole time.
    _all = _buildSearchableList(const []);
    _fetchAllSubCategories();
  }

  /// Fetches every category's sub-categories (the only way to get them —
  /// see this screen's own doc) in parallel and merges the results into
  /// [_all], so a sub-category search finds every real sub-category, not
  /// just whichever happen to also be in the curated "popular" list.
  Future<void> _fetchAllSubCategories() async {
    final results = await Future.wait(
      widget.categories.map((c) => _fetchSubCategoriesFor(c.id)),
    );
    if (!mounted) return;
    setState(() {
      _all = _buildSearchableList(results.expand((r) => r).toList());
      _isLoadingSubCategories = false;
    });
  }

  /// Best-effort per category — one category's fetch failing shouldn't
  /// blank out every other category's sub-categories from search.
  Future<List<(int categoryId, ServiceSubCategory sub)>> _fetchSubCategoriesFor(
    int categoryId,
  ) async {
    try {
      final response = await _apiService.get(
        '/customer/services/$categoryId/providers',
      );
      if (response.statusCode != 200 || response.data['is_success'] != true) {
        return const [];
      }
      final data = response.data['data'] as Map<String, dynamic>;
      return (data['subCategories'] as List<dynamic>? ?? [])
          .map(
            (e) => (
              categoryId,
              ServiceSubCategory.fromJson(e as Map<String, dynamic>),
            ),
          )
          .toList();
    } catch (e) {
      debugPrint(
        'Search sub-categories fetch error (category $categoryId): $e',
      );
      return const [];
    }
  }

  /// Merges [ServiceSearchScreen.categories], [subCategories] (every
  /// category's own sub-categories, from [_fetchAllSubCategories]) and
  /// [ServiceSearchScreen.popularServices] into one searchable list. A
  /// category already present in [ServiceSearchScreen.categories] is not
  /// duplicated just because it also appears as a top-level row in the
  /// popular list; a sub-category already present in [subCategories] is
  /// not duplicated either, but the popular list's own image for it (when
  /// it has one) is preferred over the plain per-category one.
  List<SearchableService> _buildSearchableList(
    List<(int categoryId, ServiceSubCategory sub)> subCategories,
  ) {
    final categoryIds = widget.categories.map((c) => c.id).toSet();
    final categoryNames = {
      for (final c in widget.categories) c.id: c.categoryName,
    };
    final popularImageBySubId = {
      for (final s in widget.popularServices)
        if (!s.isTopLevel && s.image != null) s.id: s.image!,
    };

    final result = widget.categories
        .map(
          (c) =>
              SearchableService(id: c.id, name: c.categoryName, image: c.image),
        )
        .toList();

    final seenSubIds = <int>{};
    for (final (categoryId, sub) in subCategories) {
      if (!seenSubIds.add(sub.id)) continue; // already added
      result.add(
        SearchableService(
          id: sub.id,
          name: sub.categoryName,
          parentId: categoryId,
          parentName: categoryNames[categoryId],
          image: popularImageBySubId[sub.id] ?? sub.image,
        ),
      );
    }

    for (final service in widget.popularServices) {
      if (service.isTopLevel) {
        if (categoryIds.contains(service.id)) continue; // already listed
        result.add(
          SearchableService(
            id: service.id,
            name: service.categoryName,
            image: service.image,
          ),
        );
        continue;
      }
      if (!seenSubIds.add(service.id)) continue; // already listed above
      result.add(
        SearchableService(
          id: service.id,
          name: service.categoryName,
          parentId: service.parentId,
          parentName: categoryNames[service.parentId],
          image: service.image,
        ),
      );
    }
    return result;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<SearchableService> get _filtered {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return const [];
    return _all.where((s) => s.name.toLowerCase().contains(query)).toList();
  }

  void _select(SearchableService service) {
    if (service.isTopLevel) {
      widget.onSelectCategory(
        ServiceCategory(id: service.id, categoryName: service.name),
      );
      return;
    }
    widget.onSelectPopularService(
      PopularService(
        id: service.id,
        categoryName: service.name,
        parentId: service.parentId,
        image: service.image,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final query = _query.trim();
    final results = _filtered;

    return Scaffold(
      backgroundColor: AppColors.screenBg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MiniHeader(title: l10n.searchResultsTitle),
              Stack(
                alignment: Alignment.centerLeft,
                children: [
                  TextField(
                    controller: _searchController,
                    autofocus: true,
                    onChanged: (value) => setState(() => _query = value),
                    decoration: appInputDecoration('').copyWith(
                      prefixIcon: const Icon(
                        Icons.search,
                        size: 20,
                        color: Color(0xFF8391A3),
                      ),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close, size: 18),
                              color: const Color(0xFF8391A3),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _query = '');
                              },
                            ),
                    ),
                  ),
                  // Replaces the TextField's own static hintText — a plain
                  // InputDecoration.hintText can't animate on its own —
                  // only shown while the field is empty, same as a real
                  // hint disappears once the customer starts typing.
                  if (_query.isEmpty)
                    IgnorePointer(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 48, right: 40),
                        child: AnimatedSearchHint(
                          hints: [
                            l10n.searchHintCategory,
                            l10n.searchHintSubCategory,
                            l10n.searchHintAcInstallation,
                            l10n.searchHintCarpenter,
                          ],
                          style: const TextStyle(
                            fontSize: 14,
                            color: Color(0xFFA3AFBD),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Expanded(
                child: query.isEmpty
                    ? Center(
                        child: Text(
                          l10n.searchServicesPrompt,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.muted,
                          ),
                        ),
                      )
                    : results.isEmpty && _isLoadingSubCategories
                    // Avoids briefly flashing "no matches" for a
                    // sub-category that's real but hasn't arrived yet from
                    // _fetchAllSubCategories.
                    ? const Center(child: CircularProgressIndicator())
                    : results.isEmpty
                    ? Center(
                        child: EmptyStateCard(
                          title: l10n.noCategoriesMatchSearch,
                        ),
                      )
                    : ListView.separated(
                        itemCount: results.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, i) => _SearchResultRow(
                          service: results[i],
                          onTap: () => _select(results[i]),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchResultRow extends StatelessWidget {
  const _SearchResultRow({required this.service, required this.onTap});

  final SearchableService service;
  final VoidCallback onTap;

  static Widget _fallbackIcon(SearchableService service) => FaIcon(
    service.isTopLevel ? FontAwesomeIcons.layerGroup : FontAwesomeIcons.tag,
    size: 14,
    color: AppColors.greenDark,
  );

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.line),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: AppColors.mint,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: service.image != null && service.image!.isNotEmpty
                    ? CachedNetworkImage(
                        fadeInDuration: Duration.zero,
                        placeholder: (context, url) => const SkeletonBox(),
                        imageUrl: service.image!,
                        width: 36,
                        height: 36,
                        fit: BoxFit.cover,
                        errorWidget: (context, url, error) =>
                            _fallbackIcon(service),
                      )
                    : _fallbackIcon(service),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      service.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                    if (service.parentName != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        service.parentName!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right,
                size: 20,
                color: Color(0xFFA3AFBD),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
