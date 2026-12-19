import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// The published policies (RL-002).
class LegalLinks {
  LegalLinks._();

  static final privacy = Uri.parse('https://amazingpathkids.com/privacy');
  static final terms = Uri.parse('https://amazingpathkids.com/terms');
}

/// Opens a policy page; false when nothing could open it.
typedef LegalLinkOpener = Future<bool> Function(Uri uri);

/// In an in-app browser sheet so the parent stays in the app, falling back
/// to the default browser.
final legalLinkOpenerProvider = Provider<LegalLinkOpener>(
  (_) => (uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.inAppBrowserView)) return true;
    } catch (_) {}
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  },
);

/// Tap handlers for Terms and Privacy links inside a line of text, disposed
/// with the state that shows them.
mixin LegalLinkTaps<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  late final termsTap = TapGestureRecognizer()
    ..onTap = () => ref.read(legalLinkOpenerProvider)(LegalLinks.terms);
  late final privacyTap = TapGestureRecognizer()
    ..onTap = () => ref.read(legalLinkOpenerProvider)(LegalLinks.privacy);

  @override
  void dispose() {
    termsTap.dispose();
    privacyTap.dispose();
    super.dispose();
  }
}
