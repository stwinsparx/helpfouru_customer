import 'package:flutter/material.dart';
import '../core/services/api_service.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// Bottom sheet for rating a completed order — a 1-5 star picker plus an
/// optional comment. Opened from the Orders list's "Rate Service" action
/// and from Order Detail's own action area once an order is completed.
///
/// Submits to `POST /api/reviews` with `{ provider_id, order_id, rating,
/// review }` — `provider_id`/`order_id`/`rating` are required by the
/// backend (`review` is optional), so [providerId] must be known before
/// this sheet is opened; callers with no provider id for this order
/// shouldn't show the "Rate Service" action at all.
Future<void> showRatingSheet(
  BuildContext context, {
  required int orderId,
  required int providerId,
  required String serviceName,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0xCC12243B),
    builder: (context) => _RatingSheet(
      orderId: orderId,
      providerId: providerId,
      serviceName: serviceName,
    ),
  );
}

class _RatingSheet extends StatefulWidget {
  const _RatingSheet({
    required this.orderId,
    required this.providerId,
    required this.serviceName,
  });

  final int orderId;
  final int providerId;
  final String serviceName;

  @override
  State<_RatingSheet> createState() => _RatingSheetState();
}

class _RatingSheetState extends State<_RatingSheet> {
  final _apiService = ApiService();
  final _commentController = TextEditingController();
  int _stars = 0;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context);
    if (_stars == 0) {
      showAppToast(context, l10n.ratingRequiredToast);
      return;
    }
    setState(() => _isSubmitting = true);
    var didSucceed = false;
    String? errorMessage;
    try {
      final response = await _apiService.post(
        '/reviews',
        data: {
          'provider_id': widget.providerId,
          'order_id': widget.orderId,
          'rating': _stars,
          'review': _commentController.text.trim(),
        },
      );
      didSucceed = response.data['is_success'] == true;
      if (!didSucceed) errorMessage = response.data['message'] as String?;
    } catch (e) {
      debugPrint('Submit rating API error: $e');
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
    if (!mounted) return;
    if (!didSucceed) {
      showAppToast(context, errorMessage ?? l10n.couldNotSubmitRatingToast);
      return;
    }
    showAppToast(context, l10n.ratingSubmittedToast);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.only(top: 60),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          ),
          child: SingleChildScrollView(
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
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.rateYourExperienceTitle,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.rateYourExperienceSubtitle(widget.serviceName),
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(5, (i) {
                          final filled = i < _stars;
                          return GestureDetector(
                            onTap: () => setState(() => _stars = i + 1),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              child: Icon(
                                filled
                                    ? Icons.star_rounded
                                    : Icons.star_outline_rounded,
                                size: 38,
                                color: filled
                                    ? AppColors.star
                                    : const Color(0xFFCBD4DD),
                              ),
                            ),
                          );
                        }),
                      ),
                      const SizedBox(height: 18),
                      TextField(
                        controller: _commentController,
                        minLines: 3,
                        maxLines: 5,
                        decoration: appInputDecoration(l10n.ratingCommentHint),
                      ),
                      const SizedBox(height: 16),
                      PrimaryButton(
                        label: _isSubmitting
                            ? l10n.submittingRating
                            : l10n.submitRatingButton,
                        onTap: _isSubmitting ? null : _submit,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
