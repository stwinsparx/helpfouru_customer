import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../core/services/api_service.dart';
import '../l10n/app_localizations.dart';
import '../models/faq.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// Icons/colors cycled across however many categories the API returns —
/// there's no icon data in the FAQ category response itself, so these are
/// purely cosmetic, assigned by position rather than tied to any specific
/// category name.
const _categoryIcons = [
  FontAwesomeIcons.receipt,
  FontAwesomeIcons.creditCard,
  FontAwesomeIcons.userGear,
  FontAwesomeIcons.truck,
  FontAwesomeIcons.shieldHalved,
  FontAwesomeIcons.circleQuestion,
];
const _categoryColors = [
  AppColors.blue,
  AppColors.green,
  AppColors.purple,
  AppColors.danger,
  AppColors.warning,
];

/// Support hub reached from Profile → Help & Support.
///
/// FAQs come from `GET /customer/faqs?type=customer` (grouped by category,
/// same shape the provider app's own Help & Support screen reads from
/// `GET /provider/faqs`) — `type=customer` lets a shared backend endpoint
/// tell this app's FAQ set apart from the provider app's own call to the
/// same route. A search box and a 2-column category card grid (replacing
/// this screen's original separate "Quick Help" card row and the FAQ
/// section's own chip-style filter) filter the fetched list client-side,
/// same behavior as that screen. Falls back to a small static FAQ set (the
/// original hardcoded list this screen shipped with) if the call fails or
/// returns nothing, so the screen never looks broken or empty.
class HelpSupportScreen extends StatefulWidget {
  const HelpSupportScreen({super.key});

  @override
  State<HelpSupportScreen> createState() => _HelpSupportScreenState();
}

class _HelpSupportScreenState extends State<HelpSupportScreen> {
  final _apiService = ApiService();
  final _searchController = TextEditingController();

  bool _isLoadingFaqs = true;
  List<FaqCategory> _faqCategories = [];
  String _searchQuery = '';
  String? _selectedCategory;
  int? _open;

  @override
  void initState() {
    super.initState();
    _loadFaqs();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadFaqs() async {
    try {
      // 'type': 'customer' so a shared backend endpoint can return the
      // right FAQ set for this app vs. the provider app's own call to the
      // same route.
      final response = await _apiService.get(
        '/customer/faqs',
        queryParameters: {'type': 'customer'},
      );
      if (response.statusCode == 200 && response.data['is_success'] == true) {
        final categories =
            (response.data['data']?['categories'] as List<dynamic>?) ?? [];
        setState(
          () => _faqCategories = categories
              .map((c) => FaqCategory.fromJson(c as Map<String, dynamic>))
              .toList(),
        );
      }
    } catch (e) {
      debugPrint('FAQ load error: $e');
    } finally {
      if (mounted) setState(() => _isLoadingFaqs = false);
    }
  }

  /// Static fallback FAQs — used verbatim as this screen's own [_open]
  /// accordion rows when [_faqCategories] couldn't be loaded, so a failed
  /// fetch doesn't leave the FAQ section empty.
  List<(String, String)> _fallbackFaqs(AppLocalizations l10n) => [
    (l10n.faqRescheduleQuestion, l10n.faqRescheduleAnswer),
    (l10n.faqChargedQuestion, l10n.faqChargedAnswer),
    (l10n.faqRefundQuestion, l10n.faqRefundAnswer),
    (l10n.faqVerifiedQuestion, l10n.faqVerifiedAnswer),
    (l10n.faqComplaintQuestion, l10n.faqComplaintAnswer),
  ];

  /// [_faqCategories] flattened into the same `(question, answer)` shape
  /// the accordion already renders, applying the search query (over both
  /// question and answer) and the selected category chip — mirrors the
  /// provider screen's own client-side filtering, just normalized to a
  /// flat list since this app's accordion isn't grouped by category
  /// heading the way that screen's is.
  List<(String, String)> _filteredApiFaqs() {
    final query = _searchQuery.trim().toLowerCase();
    final result = <(String, String)>[];
    for (final category in _faqCategories) {
      if (_selectedCategory != null && category.category != _selectedCategory) {
        continue;
      }
      for (final faq in category.faqs) {
        if (query.isNotEmpty) {
          final matchesQuestion = faq.question.toLowerCase().contains(query);
          final matchesAnswer =
              faq.answer?.toLowerCase().contains(query) ?? false;
          if (!matchesQuestion && !matchesAnswer) continue;
        }
        result.add((faq.question, faq.answer ?? ''));
      }
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final usingApiFaqs = _faqCategories.isNotEmpty;
    final faqs = usingApiFaqs ? _filteredApiFaqs() : _fallbackFaqs(l10n);
    return Scaffold(
      backgroundColor: AppColors.screenBg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            MiniHeader(title: l10n.helpSupportTitle),

            // Contact banner.
            Container(
              padding: const EdgeInsets.all(17),
              decoration: BoxDecoration(
                gradient: AppGradients.banner,
                borderRadius: BorderRadius.circular(17),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.hereToHelp,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l10n.supportRepliesWithinMinutes,
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: Color(0xD9FFFFFF),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            SectionHead(title: l10n.faqTitle),
            TextField(
              controller: _searchController,
              onChanged: (value) => setState(() {
                _searchQuery = value;
                _open = null;
              }),
              decoration: appInputDecoration(l10n.searchFaqsHint).copyWith(
                prefixIcon: const Icon(
                  Icons.search,
                  size: 20,
                  color: AppColors.muted,
                ),
              ),
            ),
            const SizedBox(height: 10),
            // Category chips only make sense once real categories have
            // loaded from the API — the static fallback list has no
            // category grouping to filter by.
            if (usingApiFaqs) ...[
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 2.4,
                children: [
                  _CategoryCard(
                    icon: FontAwesomeIcons.layerGroup,
                    color: AppColors.blue,
                    label: l10n.allLabel,
                    selected: _selectedCategory == null,
                    onTap: () => setState(() {
                      _selectedCategory = null;
                      _open = null;
                    }),
                  ),
                  for (var i = 0; i < _faqCategories.length; i++)
                    _CategoryCard(
                      icon: _categoryIcons[i % _categoryIcons.length],
                      color: _categoryColors[i % _categoryColors.length],
                      label: _faqCategories[i].category,
                      selected: _selectedCategory == _faqCategories[i].category,
                      onTap: () => setState(() {
                        _selectedCategory = _faqCategories[i].category;
                        // _open is an index into the filtered list, not a
                        // stable id — switching categories reshuffles
                        // what's at that index, so leaving it set shows
                        // the wrong answer expanded under a different
                        // question.
                        _open = null;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 14),
            ],
            if (_isLoadingFaqs)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (faqs.isEmpty)
              EmptyStateCard(title: l10n.noMatchingFaqsMessage)
            else
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: AppColors.line),
                  borderRadius: BorderRadius.circular(15),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: List.generate(faqs.length, (i) {
                    final (q, a) = faqs[i];
                    final open = _open == i;
                    return Container(
                      decoration: BoxDecoration(
                        border: i == faqs.length - 1
                            ? null
                            : const Border(
                                bottom: BorderSide(color: Color(0xFFEDF1F4)),
                              ),
                      ),
                      child: Column(
                        children: [
                          InkWell(
                            onTap: () =>
                                setState(() => _open = open ? null : i),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 13,
                                vertical: 14,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      q,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.ink,
                                        height: 1.35,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  FaIcon(
                                    open
                                        ? FontAwesomeIcons.chevronUp
                                        : FontAwesomeIcons.chevronDown,
                                    size: 11,
                                    color: AppColors.muted,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          AnimatedCrossFade(
                            firstChild: const SizedBox(
                              width: double.infinity,
                              height: 0,
                            ),
                            secondChild: Padding(
                              padding: const EdgeInsets.fromLTRB(13, 0, 34, 14),
                              child: SizedBox(
                                width: double.infinity,
                                child: Text(
                                  a,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.muted,
                                    height: 1.55,
                                  ),
                                ),
                              ),
                            ),
                            crossFadeState: open
                                ? CrossFadeState.showSecond
                                : CrossFadeState.showFirst,
                            duration: const Duration(milliseconds: 200),
                          ),
                        ],
                      ),
                    );
                  }),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A single FAQ-category tile in the grid replacing the old chip row —
/// selecting one filters the FAQ list below the same way a chip did, just
/// shown as a card (icon + label) to match the "Browse by Category" look
/// the rest of the screen's cards already use.
class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.icon,
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final FaIconData icon;
  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? color.withValues(alpha: 0.08) : Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            border: Border.all(color: selected ? color : AppColors.line),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: FaIcon(icon, size: 13, color: color),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                    color: selected ? color : AppColors.ink,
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
