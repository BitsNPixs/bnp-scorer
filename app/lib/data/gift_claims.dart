import 'dart:convert';
import 'dart:io';

import 'accounts.dart';

/// How the winner wants BNP to reach them. Stored by name.
enum ReachBy {
  whatsapp('WhatsApp'),
  call('Call');

  const ReachBy(this.label);

  final String label;
}

/// Where to send a gift. Checked again by the claimGift Function.
class GiftAddress {
  const GiftAddress({required this.line1, this.line2, required this.town, required this.pin, this.state});

  final String line1;
  final String? line2;
  final String town;

  /// India's six-digit PIN code.
  final String pin;
  final String? state;

  Map<String, Object?> toJson() => {'line1': line1, 'line2': line2, 'town': town, 'pin': pin, 'state': state};

  /// What is wrong with a typed address, or null when it will do.
  static String? problem({required String line1, required String town, required String pin}) {
    if (line1.trim().isEmpty) return 'Add your house and street.';
    if (town.trim().isEmpty) return 'Add your town or city.';
    if (!RegExp(r'^[1-9][0-9]{5}$').hasMatch(pin.trim())) return 'The PIN code is six digits.';
    return null;
  }
}

class GiftClaimException implements Exception {
  const GiftClaimException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Claiming a hat-trick gift. Tests use a fake.
abstract interface class GiftClaims {
  /// Sends the winner's claim. Throws [GiftClaimException] with words to show.
  Future<void> claim({required String awardId, required String name, required ReachBy reach, required GiftAddress address});
}

/// The claimGift Function (cloud/functions/src/gifts.ts), called the way
/// Firebase callables are: a JSON `data` body and the sign-in token. The
/// number on the claim is the one on the account, never sent from here.
class HttpGiftClaims implements GiftClaims {
  HttpGiftClaims(this._accounts, {required String functionsBase, HttpClient? client})
      : _url = Uri.parse('$functionsBase/claimGift'),
        _client = client ?? HttpClient();

  final Accounts _accounts;
  final Uri _url;
  final HttpClient _client;

  @override
  Future<void> claim({required String awardId, required String name, required ReachBy reach, required GiftAddress address}) async {
    final token = await _accounts.idToken();
    if (token == null) throw const GiftClaimException('Sign in again, then claim.');
    final String text;
    final int status;
    try {
      final request = await _client.postUrl(_url).timeout(const Duration(seconds: 20));
      request.headers
        ..set(HttpHeaders.authorizationHeader, 'Bearer $token')
        ..contentType = ContentType.json;
      request.write(jsonEncode({
        'data': {'awardId': awardId, 'name': name, 'reach': reach.name, 'address': address.toJson()},
      }));
      final response = await request.close().timeout(const Duration(seconds: 30));
      text = await response.transform(utf8.decoder).join();
      status = response.statusCode;
    } on Object {
      throw const GiftClaimException('Could not reach BNP Scorer. Check your connection and try again.');
    }
    if (status != 200) throw GiftClaimException(errorMessageOf(text));
  }

  /// The words a callable's error carries, or a general line.
  static String errorMessageOf(String body) {
    try {
      final error = (jsonDecode(body) as Map<String, Object?>)['error'];
      final message = error is Map ? error['message'] : null;
      if (message is String && message.isNotEmpty) return message;
    } on Object {
      // Not JSON: fall through.
    }
    return 'Could not send your claim. Try again.';
  }
}
