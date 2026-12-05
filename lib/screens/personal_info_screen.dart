import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../widgets/skeleton.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import '../core/services/api_service.dart';
import '../core/services/token_storage.dart';
import '../models/current_user.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// Editable account details reached from Profile → Personal Information.
///
/// Name, email and photo are saved via `POST /auth/save-detail`'s
/// `userDetail` block — the same endpoint `SaveProfileScreen` already uses
/// right after onboarding, reused here for a returning customer's edits.
/// `userDetail.zone_id` is carried through unchanged from whatever's
/// already on the stored auth record (this screen doesn't offer a way to
/// change it), since the backend expects the full object on every save,
/// not just the fields that changed. Address editing stays entirely on the
/// separate Saved Addresses screen — this call's own `addressDetail` block
/// is deliberately left out here to avoid two different flows editing the
/// same data through two different endpoints.
class PersonalInfoScreen extends StatefulWidget {
  const PersonalInfoScreen({super.key});

  @override
  State<PersonalInfoScreen> createState() => _PersonalInfoScreenState();
}

class _PersonalInfoScreenState extends State<PersonalInfoScreen> {
  final _apiService = ApiService();
  final _picker = ImagePicker();
  final _name = TextEditingController();
  final _mobile = TextEditingController();
  final _email = TextEditingController();

  bool _dirty = false;
  bool _isSaving = false;
  bool _isUploadingPhoto = false;
  String _initials = '?';

  /// The rest of the stored `user` object (zone_id, existing photo url,
  /// etc.) — carried through on save untouched except for whatever this
  /// screen actually edits (name/email/photo), since `save-detail` expects
  /// the full `userDetail` object each time, not a partial patch.
  Map<String, dynamic> _userData = const {};

  /// Set once a new photo is picked and uploaded — overrides
  /// `_userData['img']` in the save payload and as what the avatar shows,
  /// without needing a full profile refetch just to see the new photo.
  String? _uploadedPhotoUrl;

  /// What the avatar actually shows — a freshly uploaded photo takes
  /// priority over whatever was already on the stored user record.
  String? get _currentPhotoUrl {
    final uploaded = _uploadedPhotoUrl;
    if (uploaded != null && uploaded.isNotEmpty) return uploaded;
    final existing = _userData['img'] as String?;
    return (existing != null && existing.isNotEmpty) ? existing : null;
  }

  List<TextEditingController> get _controllers => [_name, _email];

  @override
  void initState() {
    super.initState();
    _loadCurrentUser();
    for (final c in _controllers) {
      c.addListener(_markDirty);
    }
  }

  /// Fetches the latest profile from `GET /auth/me` (bound to this
  /// screen's `RefreshIndicator`, and also called once on open) so the
  /// fields shown here reflect whatever's actually saved server-side —
  /// e.g. a change made in another session — rather than only whatever
  /// was last cached locally. Falls back to the cached copy if the call
  /// fails, same "never look logged-out over a flaky connection" reasoning
  /// as `CurrentUser.load`, which this intentionally duplicates rather
  /// than calls: that helper only returns the trimmed name/email/phone
  /// shape, but this screen needs the rest of the raw `user` object too
  /// (`img`, and anything else `save-detail` expects echoed back
  /// unchanged).
  Future<void> _loadCurrentUser() async {
    Map<String, dynamic>? user;
    try {
      final response = await _apiService.get('/auth/me');
      final isSuccess =
          response.data is Map && response.data['is_success'] == true;
      if (isSuccess) {
        user = response.data['data']?['user'] as Map<String, dynamic>?;
        if (user != null) {
          final authData = await TokenStorage.readAuthData();
          await TokenStorage.saveAuthData({...authData ?? {}, 'user': user});
        }
      }
    } catch (e) {
      debugPrint('Personal info /auth/me fetch error: $e');
    }
    if (user == null) {
      final authData = await TokenStorage.readAuthData();
      user = authData?['user'] as Map<String, dynamic>?;
    }
    if (!mounted || user == null) return;
    final name = user['name'] as String? ?? '';
    _name.text = name;
    _mobile.text = user['phone'] as String? ?? '';
    _email.text = user['email'] as String? ?? '';
    setState(() {
      _userData = user!;
      _initials = _initialsFor(name);
      _dirty = false;
      // A freshly fetched profile supersedes whatever was uploaded in this
      // session's local state — otherwise a pull-to-refresh right after
      // picking a new photo (but before saving) would keep showing the
      // not-yet-saved pick instead of the server's own current value.
      _uploadedPhotoUrl = null;
    });
  }

  String _initialsFor(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    final letters = parts.take(2).map((p) => p[0].toUpperCase()).join();
    return letters.isEmpty ? '?' : letters;
  }

  void _markDirty() {
    if (!_dirty) setState(() => _dirty = true);
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    _mobile.dispose();
    super.dispose();
  }

  Future<void> _changePhoto() async {
    final l10n = AppLocalizations.of(context);
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => _photoSheet(
        children: [
          _photoSheetOption(
            icon: Icons.photo_camera_rounded,
            label: l10n.takePhotoOption,
            onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
          ),
          _photoSheetOption(
            icon: Icons.photo_library_rounded,
            label: l10n.chooseFromGalleryOption,
            onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
          ),
        ],
      ),
    );
    if (source == null || !mounted) return;
    // Downscaled at pick time: uCrop fails on full-size camera photos (its
    // temp "scaled_" file goes missing), and a profile photo doesn't need more.
    final picked = await _picker.pickImage(
      source: source,
      maxWidth: 1024,
      maxHeight: 1024,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;

    // Crop straight away; cancelling the crop screen leaves the photo unchanged.
    final cropped = await ImageCropper().cropImage(
      sourcePath: picked.path,
      aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
      compressQuality: 85,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: l10n.cropPhotoTitle,
          toolbarColor: AppColors.green,
          toolbarWidgetColor: Colors.white,
          lockAspectRatio: true,
        ),
        IOSUiSettings(title: l10n.cropPhotoTitle, aspectRatioLockEnabled: true),
      ],
    );
    if (cropped == null || !mounted) return;
    final path = cropped.path;

    setState(() => _isUploadingPhoto = true);
    try {
      final url = await _apiService.uploadFileTo(
        '/upload/public',
        path,
        fileKey: 'image',
      );
      if (!mounted) return;
      setState(() {
        _uploadedPhotoUrl = url;
        _dirty = true;
      });
    } catch (e) {
      debugPrint('Profile photo upload error: $e');
      if (mounted) showAppToast(context, l10n.photoUploadFailedToast);
    } finally {
      if (mounted) setState(() => _isUploadingPhoto = false);
    }
  }

  Widget _photoSheet({required List<Widget> children}) {
    return SafeArea(
      child: Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }

  Widget _photoSheetOption({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return ListTile(
      leading: Icon(icon, color: AppColors.blue),
      title: Text(label),
      onTap: onTap,
    );
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    FocusScope.of(context).unfocus();
    setState(() => _isSaving = true);
    var didSucceed = false;
    String? errorMessage;
    try {
      final response = await _apiService.post(
        '/auth/save-detail',
        data: {
          'userDetail': {
            ..._userData,
            'name': _name.text.trim(),
            'email': _email.text.trim(),
            'img': _uploadedPhotoUrl ?? _userData['img'],
          },
        },
      );
      didSucceed = response.data['is_success'] == true;
      if (!didSucceed) {
        errorMessage = response.data['message'] as String?;
      }
    } catch (e) {
      debugPrint('Save personal info API error: $e');
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
    if (!mounted) return;
    if (!didSucceed) {
      showAppToast(context, errorMessage ?? l10n.couldNotSaveProfile);
      return;
    }
    // Keeps the locally-stored auth record in step with what was just
    // saved, so re-opening this screen (or anything else reading
    // CurrentUser) reflects the edit without needing a full re-login.
    final authData = await TokenStorage.readAuthData();
    if (authData != null) {
      final updatedUser = Map<String, dynamic>.from(_userData)
        ..['name'] = _name.text.trim()
        ..['email'] = _email.text.trim()
        ..['img'] = _uploadedPhotoUrl ?? _userData['img'];
      await TokenStorage.saveAuthData({...authData, 'user': updatedUser});
      if (!mounted) return;
      setState(() => _userData = updatedUser);
    }
    if (!mounted) return;
    setState(() => _dirty = false);
    CurrentUser.notifyChanged();
    showAppToast(context, l10n.profileUpdatedToast);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: AppColors.screenBg,
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColors.blue,
          onRefresh: _loadCurrentUser,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              MiniHeader(title: l10n.personalInformationHeader),

              // Avatar with a change-photo affordance.
              Center(
                child: Column(
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        GestureDetector(
                          onTap: _isUploadingPhoto ? null : _changePhoto,
                          child: Container(
                            width: 84,
                            height: 84,
                            alignment: Alignment.center,
                            clipBehavior: Clip.antiAlias,
                            decoration: const BoxDecoration(
                              gradient: AppGradients.avatar,
                              shape: BoxShape.circle,
                            ),
                            child: _currentPhotoUrl != null
                                ? CachedNetworkImage(
                                    fadeInDuration: Duration.zero,
                                    placeholder: (context, url) =>
                                        const SkeletonBox(),
                                    imageUrl: _currentPhotoUrl!,
                                    width: 84,
                                    height: 84,
                                    fit: BoxFit.cover,
                                    errorWidget: (context, url, error) => Text(
                                      _initials,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 28,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  )
                                : Text(
                                    _initials,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 28,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                          ),
                        ),
                        Positioned(
                          right: -2,
                          bottom: -2,
                          child: GestureDetector(
                            onTap: _isUploadingPhoto ? null : _changePhoto,
                            child: Container(
                              width: 30,
                              height: 30,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: AppColors.line,
                                  width: 2,
                                ),
                              ),
                              child: _isUploadingPhoto
                                  ? const Padding(
                                      padding: EdgeInsets.all(7),
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const FaIcon(
                                      FontAwesomeIcons.camera,
                                      size: 12,
                                      color: AppColors.blue,
                                    ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Pill(label: l10n.verifiedAccountBadge, fontSize: 9),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.basicDetails,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    LabeledField(
                      label: l10n.fullNameLabel,
                      child: TextField(
                        controller: _name,
                        textCapitalization: TextCapitalization.words,
                        decoration: appInputDecoration(l10n.enterYourNameHint),
                      ),
                    ),
                    LabeledField(
                      label: l10n.mobileNumberFieldLabel,
                      child: TextField(
                        controller: _mobile,
                        // Verified via OTP at login/onboarding — not something
                        // this screen lets the customer silently change.
                        readOnly: true,
                        keyboardType: TextInputType.phone,
                        decoration:
                            appInputDecoration(
                              l10n.enterMobileNumberHint,
                            ).copyWith(
                              fillColor: const Color(0xFFF1F4F7),
                              filled: true,
                              prefixIcon: const Padding(
                                padding: EdgeInsets.only(left: 14, right: 8),
                                child: Text(
                                  '+91',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.ink,
                                  ),
                                ),
                              ),
                              prefixIconConstraints: const BoxConstraints(
                                minWidth: 0,
                                minHeight: 0,
                              ),
                            ),
                      ),
                    ),
                    LabeledField(
                      label: l10n.emailAddressLabel,
                      child: TextField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        decoration: appInputDecoration(l10n.emailHint),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 6),

              PrimaryButton(
                label: _isSaving
                    ? l10n.saving
                    : (_dirty ? l10n.saveChanges : l10n.saved),
                onTap: (!_dirty || _isSaving) ? null : _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
