import 'dart:async';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../core/services/api_service.dart';
import '../l10n/app_localizations.dart';
import '../models/app_state.dart';
import '../models/emergency_contact.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// Full-screen emergency contact list, fetched from
/// `GET /provider/emergency-contacts` — reached from the Home screen's
/// emergency FAB.
///
/// `zone_id` is sent when [AppState.zoneId] has resolved (from
/// `GET /customer/zone`, see `AppState.loadZone`); omitted entirely
/// otherwise, matching the backend's existing "no zone_id = no zone filter"
/// convention for other admin-configured, per-zone data (see
/// `GET /customer/slots`).
class EmergencyContactsScreen extends StatefulWidget {
  const EmergencyContactsScreen({super.key});

  @override
  State<EmergencyContactsScreen> createState() =>
      _EmergencyContactsScreenState();
}

class _EmergencyContactsScreenState extends State<EmergencyContactsScreen> {
  final _apiService = ApiService();
  bool _isLoading = true;
  List<EmergencyContact> _contacts = const [];

  @override
  void initState() {
    super.initState();
    // Deferred to post-frame rather than called directly here: this screen
    // reads `AppStateScope.of(context)` inside `_fetchContacts` for
    // `zoneId`, and `initState`'s context isn't yet fully attached to the
    // element tree for an `InheritedWidget` lookup — calling it straight
    // from `initState` could silently resolve against a stale/incomplete
    // dependency, which is why the first load could end up not actually
    // firing the request while a later pull-to-refresh (called well after
    // the first frame) always worked.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fetchContacts();
    });
  }

  Future<void> _fetchContacts() async {
    setState(() => _isLoading = true);
    try {
      final zoneId = AppStateScope.of(context).zoneId;
      final response = await _apiService.get(
        '/provider/emergency-contacts',
        queryParameters: zoneId != null ? {'zone_id': zoneId} : null,
      );
      if (response.statusCode == 200 && response.data['is_success'] == true) {
        final data = response.data['data'];
        final rows =
            (data is Map ? data['contacts'] ?? data['emergencyContacts'] : data)
                as List<dynamic>;
        final contacts = rows
            .map((e) => EmergencyContact.fromJson(e as Map<String, dynamic>))
            .toList();
        setState(() => _contacts = contacts);
      }
    } catch (e) {
      debugPrint('Emergency contacts API error: $e');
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
          color: AppColors.danger,
          onRefresh: _fetchContacts,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              MiniHeader(title: l10n.emergencyContactsTitle),
              if (_isLoading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_contacts.isEmpty)
                EmptyStateCard(title: l10n.noEmergencyContactsFound)
              else
                ..._contacts.map((c) => _EmergencyContactRow(contact: c)),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmergencyContactRow extends StatelessWidget {
  const _EmergencyContactRow({required this.contact});
  final EmergencyContact contact;

  /// Best-effort — `POST /provider/emergency-contacts/:id/call` just logs
  /// that this contact was called, so a failure here shouldn't block or
  /// delay actually opening the dialer. Skipped entirely if the contact
  /// has no [EmergencyContact.id] to log against.
  Future<void> _logCall() async {
    final id = contact.id;
    if (id == null) return;
    try {
      await ApiService().post('/provider/emergency-contacts/$id/call');
    } catch (e) {
      debugPrint('Emergency contact call-log API error: $e');
    }
  }

  void _onCallTap(BuildContext context) {
    unawaited(_logCall());
    launchPhoneDialer(context, contact.phone);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A143250),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: Color(0xFFFDE9E9),
              shape: BoxShape.circle,
            ),
            child: const FaIcon(
              FontAwesomeIcons.headset,
              size: 16,
              color: AppColors.danger,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  contact.label,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
                if (contact.description != null &&
                    contact.description!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    contact.description!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          Material(
            color: AppColors.danger,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: contact.phone.isEmpty
                  ? null
                  : () => _onCallTap(context),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FaIcon(
                  FontAwesomeIcons.phone,
                  size: 16,
                  color: Colors.white,
                  semanticLabel: l10n.callLabel,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
