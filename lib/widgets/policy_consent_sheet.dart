import 'package:flutter/material.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:html/dom.dart' as html_dom;
import '../core/services/api_service.dart';
import '../l10n/app_localizations.dart';
import '../models/policy.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// Fetches `GET /policy/:policyId` and shows it for explicit agreement
/// before a flow continues.
///
/// Returns `true` only when the customer actively agreed; `false` if they
/// declined, dismissed the sheet, or the policy couldn't be loaded — so a
/// caller can treat anything other than `true` as "don't proceed".
Future<bool> showPolicyConsentSheet(
  BuildContext context, {
  required int policyId,
}) async {
  final agreed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0xCC12243B),
    // The whole point is an explicit decision, so a tap outside or a back
    // gesture shouldn't quietly count as agreement — both return null,
    // which this function maps to false.
    isDismissible: false,
    enableDrag: false,
    builder: (context) => _PolicyConsentSheet(policyId: policyId),
  );
  return agreed == true;
}

class _PolicyConsentSheet extends StatefulWidget {
  const _PolicyConsentSheet({required this.policyId});

  final int policyId;

  @override
  State<_PolicyConsentSheet> createState() => _PolicyConsentSheetState();
}

class _PolicyConsentSheetState extends State<_PolicyConsentSheet> {
  final _apiService = ApiService();
  bool _isLoading = true;
  Policy? _policy;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _fetchPolicy();
  }

  Future<void> _fetchPolicy() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final response = await _apiService.get('/policy/${widget.policyId}');
      final isSuccess =
          response.data is Map && response.data['is_success'] == true;
      if (response.statusCode == 200 && isSuccess) {
        final data = response.data['data'] as Map<String, dynamic>?;
        final policy = data?['policy'] as Map<String, dynamic>?;
        if (policy != null) {
          setState(() => _policy = Policy.fromJson(policy));
        } else {
          setState(() => _errorMessage = null);
        }
      } else {
        final message = response.data is Map
            ? response.data['message'] as String?
            : null;
        setState(() => _errorMessage = message);
      }
    } catch (e) {
      debugPrint('Policy API error: $e');
      if (mounted) setState(() => _errorMessage = null);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final policy = _policy;

    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.only(top: 50),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFE2E8EF),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      policy?.title.isNotEmpty == true
                          ? policy!.title
                          : l10n.termsAndConditionsTitle,
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: _isLoading
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 60),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : policy == null
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                      child: Column(
                        children: [
                          Text(
                            _errorMessage ?? l10n.somethingWentWrongTryAgain,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.muted,
                            ),
                          ),
                          const SizedBox(height: 12),
                          GestureDetector(
                            onTap: _fetchPolicy,
                            child: Text(
                              l10n.retryLabel,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: AppColors.blue,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: _PolicyHtml.build(policy.htmlContent),
                      ),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
              child: Row(
                children: [
                  Expanded(
                    child: SecondaryButton(
                      label: l10n.cancel,
                      onTap: () => Navigator.of(context).pop(false),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: PrimaryButton(
                      label: l10n.iAgreeLabel,
                      // Can't agree to a policy that isn't on screen.
                      onTap: policy == null
                          ? null
                          : () => Navigator.of(context).pop(true),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Renders the policy's HTML fragment as Flutter widgets.
///
/// The backend authors these documents with a small, stable tag set —
/// paragraphs, an `<h6>` lead-in, `<ul>/<li>` lists, `<strong>`/`<em>`
/// emphasis and `<br>` breaks — so this maps exactly those to styled text
/// instead of pulling in a general-purpose HTML renderer. Anything outside
/// that set still contributes its text content (via the recursive inline
/// walk), so an unexpected tag degrades to plain text rather than vanishing.
class _PolicyHtml {
  const _PolicyHtml._();

  static const _body = TextStyle(
    fontSize: 13,
    height: 1.55,
    color: AppColors.muted,
  );

  static List<Widget> build(String htmlContent) {
    final document = html_parser.parse(htmlContent);
    final blocks = <Widget>[];
    _walkBlocks(document.body ?? document.documentElement!, blocks);
    if (blocks.isEmpty) {
      // No recognised block tags — render whatever text the fragment has
      // rather than an empty sheet the customer can't agree to.
      final text = document.body?.text.trim() ?? '';
      if (text.isNotEmpty) {
        blocks.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(text, style: _body),
          ),
        );
      }
    }
    return [const SizedBox(height: 4), ...blocks, const SizedBox(height: 16)];
  }

  static void _walkBlocks(html_dom.Element parent, List<Widget> out) {
    for (final node in parent.children) {
      switch (node.localName) {
        case 'p':
          final spans = _inlineSpans(node, _body);
          // The source has a few empty <p></p> used as spacers; they'd
          // otherwise render as stray gaps on top of the real margins.
          if (node.text.trim().isEmpty && spans.isEmpty) continue;
          out.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text.rich(TextSpan(style: _body, children: spans)),
            ),
          );
        case 'h1':
        case 'h2':
        case 'h3':
        case 'h4':
        case 'h5':
        case 'h6':
          if (node.text.trim().isEmpty) continue;
          out.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text.rich(
                TextSpan(
                  style: _body.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                  children: _inlineSpans(
                    node,
                    _body.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                ),
              ),
            ),
          );
        case 'ul':
        case 'ol':
          final isOrdered = node.localName == 'ol';
          var index = 0;
          for (final item in node.children.where(
            (e) => e.localName == 'li',
          )) {
            index++;
            if (item.text.trim().isEmpty) continue;
            out.add(
              Padding(
                padding: const EdgeInsets.only(bottom: 7, left: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1, right: 8),
                      child: Text(
                        isOrdered ? '$index.' : '•',
                        style: _body.copyWith(
                          fontWeight: FontWeight.w800,
                          color: AppColors.greenDark,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          style: _body,
                          children: _inlineSpans(item, _body),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
        // A wrapper such as <article>/<div>/<section> holds the real blocks.
        default:
          _walkBlocks(node, out);
      }
    }
  }

  /// Flattens [element]'s inline content into spans, carrying bold/italic
  /// through nesting and turning `<br>` into a newline.
  static List<InlineSpan> _inlineSpans(
    html_dom.Element element,
    TextStyle style,
  ) {
    final spans = <InlineSpan>[];
    for (final node in element.nodes) {
      if (node is html_dom.Text) {
        // Entities are already decoded by the parser; collapse the source's
        // newlines/indentation so wrapping is driven by the layout.
        final text = node.text.replaceAll(RegExp(r'\s+'), ' ');
        if (text.isNotEmpty) spans.add(TextSpan(text: text, style: style));
        continue;
      }
      if (node is! html_dom.Element) continue;
      switch (node.localName) {
        case 'br':
          spans.add(const TextSpan(text: '\n'));
        case 'strong':
        case 'b':
          spans.addAll(
            _inlineSpans(
              node,
              style.copyWith(
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
          );
        case 'em':
        case 'i':
          spans.addAll(
            _inlineSpans(node, style.copyWith(fontStyle: FontStyle.italic)),
          );
        default:
          spans.addAll(_inlineSpans(node, style));
      }
    }
    return spans;
  }
}
