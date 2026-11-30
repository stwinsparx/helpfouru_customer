import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../core/services/api_service.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// One reported issue — `GET /jobs/issue-reports`'s `data.reports` shape.
class IssueReport {
  const IssueReport({
    required this.id,
    required this.orderId,
    required this.message,
    required this.status,
    this.resolutionNote,
    this.orderLabel,
    this.orderStatus,
    required this.createdAt,
  });

  final int id;
  final int orderId;
  final String message;
  final String status;
  final String? resolutionNote;
  final String? orderLabel;
  final String? orderStatus;
  final DateTime? createdAt;

  bool get isResolved => status.toLowerCase() != 'open';

  factory IssueReport.fromJson(Map<String, dynamic> json) {
    return IssueReport(
      id: json['id'] as int,
      orderId: json['order_id'] as int,
      message: json['message'] as String? ?? '',
      status: json['status'] as String? ?? 'open',
      resolutionNote: json['resolution_note'] as String?,
      orderLabel: json['order_label'] as String?,
      orderStatus: json['order_status'] as String?,
      createdAt: DateTime.tryParse(json['creation_dt'] as String? ?? ''),
    );
  }
}

/// Lists every issue the customer has reported across all orders — reached
/// from Account → "My Reported Issues". Fetches `GET /jobs/issue-reports`.
class ReportedIssuesScreen extends StatefulWidget {
  const ReportedIssuesScreen({super.key});

  @override
  State<ReportedIssuesScreen> createState() => _ReportedIssuesScreenState();
}

class _ReportedIssuesScreenState extends State<ReportedIssuesScreen> {
  final _apiService = ApiService();
  bool _isLoading = true;
  List<IssueReport> _reports = const [];

  @override
  void initState() {
    super.initState();
    _fetchReports();
  }

  Future<void> _fetchReports() async {
    setState(() => _isLoading = true);
    try {
      final response = await _apiService.get('/jobs/issue-reports');
      if (response.statusCode == 200 && response.data['is_success'] == true) {
        final reports =
            (response.data['data']?['reports'] as List<dynamic>?) ?? [];
        setState(
          () => _reports = reports
              .map((r) => IssueReport.fromJson(r as Map<String, dynamic>))
              .toList(),
        );
      }
    } catch (e) {
      debugPrint('Issue reports API error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: AppColors.screenBg,
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColors.green,
          onRefresh: _fetchReports,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              MiniHeader(title: l10n.reportedIssuesTitle),
              if (_isLoading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_reports.isEmpty)
                EmptyStateCard(title: l10n.noReportedIssuesMessage)
              else
                for (final report in _reports) _IssueCard(report: report),
            ],
          ),
        ),
      ),
    );
  }
}

String _formatIssueDate(DateTime? dt) {
  if (dt == null) return '';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final local = dt.toLocal();
  return '${local.day} ${months[local.month - 1]} ${local.year}';
}

class _IssueCard extends StatelessWidget {
  const _IssueCard({required this.report});

  final IssueReport report;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final (bg, fg, label) = report.isResolved
        ? (const Color(0xFFE7F8F1), AppColors.success, l10n.issueStatusResolved)
        : (AppColors.mint, AppColors.greenDark, l10n.issueStatusOpen);
    return AppCard(
      radius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  report.orderLabel?.isNotEmpty == true
                      ? report.orderLabel!
                      : l10n.orderNumberPrefix(report.orderId.toString()),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Pill(label: label, background: bg, foreground: fg, fontSize: 9.5),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            l10n.orderNumberPrefix(report.orderId.toString()),
            style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
          ),
          const SizedBox(height: 10),
          Text(
            report.message,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.ink,
              height: 1.4,
            ),
          ),
          if (report.resolutionNote != null &&
              report.resolutionNote!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF4F7FA),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FaIcon(
                    FontAwesomeIcons.circleCheck,
                    size: 12,
                    color: AppColors.success,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      report.resolutionNote!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.muted,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (report.createdAt != null) ...[
            const SizedBox(height: 10),
            Text(
              _formatIssueDate(report.createdAt),
              style: const TextStyle(fontSize: 11, color: AppColors.muted),
            ),
          ],
        ],
      ),
    );
  }
}
