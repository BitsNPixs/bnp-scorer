import 'package:url_launcher/url_launcher.dart';

/// Opens a link in another app: WhatsApp, a map, the browser.
abstract interface class ExternalLinks {
  /// False when no app could open [link].
  Future<bool> open(Uri link);
}

class PlatformExternalLinks implements ExternalLinks {
  const PlatformExternalLinks();

  @override
  Future<bool> open(Uri link) => launchUrl(link, mode: LaunchMode.externalApplication);
}

/// A WhatsApp chat with [e164] (for example +919876543210), starting with
/// [message] typed in.
Uri whatsAppLink(String e164, {String? message}) => Uri.https(
      'wa.me',
      e164.replaceAll(RegExp(r'[^0-9]'), ''),
      {'text': ?message},
    );
