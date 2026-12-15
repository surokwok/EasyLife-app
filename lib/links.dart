import 'package:url_launcher/url_launcher.dart';

/// Внешние адреса в одном месте. Проверены 07.12.2026.
/// iPhone: для открытия ссылок понадобится LSApplicationQueriesSchemes в Info.plist.
class Links {
  static const geminiKeys = 'https://aistudio.google.com/app/apikey';
  static const claudeConsole = 'https://platform.claude.com/settings/keys';
  static const claudeBilling = 'https://platform.claude.com/settings/billing';
}

/// Открывает адрес во внешнем браузере. false — открыть не удалось.
Future<bool> openLink(String url) async {
  try {
    return await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}
