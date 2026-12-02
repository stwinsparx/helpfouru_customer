import 'package:flutter/material.dart';
import '../core/services/api_service.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// Bottom sheet for reporting a problem with [orderId] — a single message
/// field, submitted to `POST /customer/orders/:orderId/report-issue` as
/// `{ message }`. Mirrors [showRatingSheet]'s sheet shape/submit flow.
Future<void> showReportIssueSheet(
  BuildContext context, {
  required int orderId,
  required String orderLabel,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0xCC12243B),
    builder: (context) =>
        _ReportIssueSheet(orderId: orderId, orderLabel: orderLabel),
  );
}

class _ReportIssueSheet extends StatefulWidget {
  const _ReportIssueSheet({required this.orderId, required this.orderLabel});

  final int orderId;
  final String orderLabel;

  @override
  State<_ReportIssueSheet> createState() => _ReportIssueSheetState();
}

class _ReportIssueSheetState extends State<_ReportIssueSheet> {
  final _apiService = ApiService();
  final _messageController = TextEditingController();
  bool _isSubmitting = false;

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context);
    final message = _messageController.text.trim();
    if (message.isEmpty) {
      showAppToast(context, l10n.reportIssueMessageRequiredToast);
      return;
    }
    setState(() => _isSubmitting = true);
    var didSucceed = false;
    String? errorMessage;
    try {
      final response = await _apiService.post(
        '/customer/orders/${widget.orderId}/report-issue',
        data: {'message': message},
      );
      didSucceed = response.data['is_success'] == true;
      if (!didSucceed) errorMessage = response.data['message'] as String?;
    } catch (e) {
      debugPrint('Report issue API error: $e');
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
    if (!mounted) return;
    if (!didSucceed) {
      showAppToast(context, errorMessage ?? l10n.couldNotSubmitReportToast);
      return;
    }
    showAppToast(context, l10n.reportSubmittedToast);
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
                        l10n.reportIssueTitle,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.reportIssueSubtitle(widget.orderLabel),
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _messageController,
                        minLines: 4,
                        maxLines: 6,
                        decoration: appInputDecoration(
                          l10n.reportIssueMessageHint,
                        ),
                      ),
                      const SizedBox(height: 16),
                      PrimaryButton(
                        label: _isSubmitting
                            ? l10n.submittingReport
                            : l10n.submitReportButton,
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
