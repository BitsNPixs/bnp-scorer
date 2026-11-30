import 'dart:convert';
import 'dart:io';

import 'accounts.dart';

/// Thrown when an account could not be deleted. The message is for players.
class AccountDeletionException implements Exception {
  const AccountDeletionException(this.message);

  final String message;
}

/// Deletes the signed-in account in the cloud: the Function
/// `deleteMyAccount` (cloud/functions/src/account.ts). Null without the cloud.
abstract interface class AccountDeletion {
  Future<void> deleteMyAccount();
}

/// Calls the Function as Firebase's callable protocol asks (a POST of
/// `{"data": {}}` with the account's ID token), so no extra package is needed.
class HttpAccountDeletion implements AccountDeletion {
  HttpAccountDeletion(this._accounts, {required String functionsBase, HttpClient? client})
      : _url = Uri.parse('$functionsBase/deleteMyAccount'),
        _client = client ?? HttpClient();

  final Accounts _accounts;
  final Uri _url;
  final HttpClient _client;

  /// Deleting many documents takes a while; the Function allows five minutes.
  static const _timeout = Duration(minutes: 5);

  @override
  Future<void> deleteMyAccount() async {
    final token = await _accounts.idToken();
    if (token == null) throw const AccountDeletionException('Sign in again, then delete.');
    try {
      final request = await _client.postUrl(_url).timeout(const Duration(seconds: 20));
      request.headers
        ..set(HttpHeaders.authorizationHeader, 'Bearer $token')
        ..contentType = ContentType.json;
      request.write(jsonEncode({'data': <String, Object?>{}}));
      final response = await request.close().timeout(_timeout);
      final text = await response.transform(utf8.decoder).join();
      if (response.statusCode != 200) {
        throw AccountDeletionException('Could not delete the account (${response.statusCode}). Try again.\n$text');
      }
    } on AccountDeletionException {
      rethrow;
    } on Object {
      throw const AccountDeletionException('Could not reach BNP Scorer. Check your connection and try again.');
    }
  }
}
