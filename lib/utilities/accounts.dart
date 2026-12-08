import 'dart:convert';

import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The accounts the app is signed in with, kept side by side.
///
/// The site hands out one token per sign-in and never revokes an older one, so a phone can hold
/// several signed-in accounts at once. This file is the only place that list is read or written.
/// The token of the account in use is mirrored into [kTokenKey], because every request, every
/// in-app site page and the whole existing session flow reads that one key; nothing else in the
/// app needs to know that more than one account exists.
const String kAccountsKey = 'accounts';
const String kActiveAccountKey = 'active_account_id';
const String kTokenKey = 'x-auth-token';

/// One signed-in account: who it is, the token the site gave it, and the profile the site
/// returned at sign-in.
class AccountSession {
  const AccountSession({
    required this.userId,
    required this.token,
    required this.user,
    this.addedAt,
  });

  final int userId;
  final String token;
  final Map<String, dynamic> user;
  final DateTime? addedAt;

  /// The name to show in an account list: the site's user_name, else the full name, else the id.
  String get label {
    for (final key in const ['user_name', 'username', 'name', 'first_name']) {
      final value = user[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    return '$userId';
  }

  /// The avatar the site returned, or null when it returned none or something that is not a web
  /// picture. Only http(s) is kept, the same rule the feed uses.
  String? get picture {
    final value = user['picture'] ?? user['user_picture'] ?? user['picture_thumb'];
    if (value is! String) return null;
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) return null;
    return trimmed;
  }

  Map<String, dynamic> toJson() => {
        'user_id': userId,
        'token': token,
        'user': user,
        if (addedAt != null) 'added_at': addedAt!.toIso8601String(),
      };

  static AccountSession? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = _asInt(raw['user_id']);
    final token = raw['token'];
    final user = raw['user'];
    if (id == null || token is! String || token.isEmpty) return null;
    final addedAt = raw['added_at'];
    return AccountSession(
      userId: id,
      token: token,
      user: user is Map ? Map<String, dynamic>.from(user) : <String, dynamic>{},
      addedAt: addedAt is String ? DateTime.tryParse(addedAt) : null,
    );
  }
}

/// The account id inside a user payload, whether the site sent it as a number or a string.
int? accountIdOf(Map<String, dynamic> user) {
  for (final key in const ['user_id', 'id']) {
    final id = _asInt(user[key]);
    if (id != null) return id;
  }
  return null;
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

/// Every stored account, in the order they were added. Unreadable storage reads as none rather
/// than throwing, so a damaged list can never lock somebody out of the sign-in screen.
Future<List<AccountSession>> readAccounts() async {
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString(kAccountsKey);
  if (raw == null || raw.isEmpty) return const [];
  Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } catch (_) {
    return const [];
  }
  if (decoded is! List) return const [];
  final accounts = <AccountSession>[];
  for (final item in decoded) {
    final account = AccountSession.fromJson(item);
    if (account == null) continue;
    if (accounts.any((a) => a.userId == account.userId)) continue;
    accounts.add(account);
  }
  return accounts;
}

/// The account in use, or null when nobody is signed in.
Future<AccountSession?> activeAccount() async {
  final prefs = await SharedPreferences.getInstance();
  final accounts = await readAccounts();
  if (accounts.isEmpty) return null;
  final id = prefs.getInt(kActiveAccountKey);
  for (final account in accounts) {
    if (account.userId == id) return account;
  }
  return accounts.first;
}

/// Store a signed-in account and make it the one in use. Signing in again with an account that is
/// already stored replaces its token and profile instead of adding a second copy.
Future<AccountSession> addAccount({
  required Map<String, dynamic> user,
  required String token,
  DateTime? addedAt,
}) async {
  final id = accountIdOf(user);
  if (id == null) throw ArgumentError('the account payload carries no user id');
  final prefs = await SharedPreferences.getInstance();
  final accounts = List<AccountSession>.from(await readAccounts());
  final session = AccountSession(userId: id, token: token, user: user, addedAt: addedAt ?? DateTime.now());
  final at = accounts.indexWhere((a) => a.userId == id);
  if (at >= 0) {
    accounts[at] = session;
  } else {
    accounts.add(session);
  }
  await _write(prefs, accounts);
  await _use(prefs, session);
  return session;
}

/// Put an already stored account back in use. Returns the account, or null when it is not stored.
Future<AccountSession?> switchAccount(int userId) async {
  final prefs = await SharedPreferences.getInstance();
  final accounts = await readAccounts();
  for (final account in accounts) {
    if (account.userId == userId) {
      await _use(prefs, account);
      return account;
    }
  }
  return null;
}

/// Forget one account. When it was the one in use, the next stored account takes over; when it was
/// the last one, the app is signed out. Returns the account now in use, or null when none is left.
Future<AccountSession?> removeAccount(int userId) async {
  final prefs = await SharedPreferences.getInstance();
  final accounts = List<AccountSession>.from(await readAccounts());
  final before = accounts.length;
  accounts.removeWhere((a) => a.userId == userId);
  if (before == accounts.length) return activeAccount();
  final wasActive = prefs.getInt(kActiveAccountKey) == userId;
  await _write(prefs, accounts);
  if (accounts.isEmpty) {
    await prefs.remove(kActiveAccountKey);
    await prefs.remove(kTokenKey);
    return null;
  }
  if (wasActive) {
    await _use(prefs, accounts.first);
    return accounts.first;
  }
  return activeAccount();
}

/// Sign out of everything.
Future<void> clearAccounts() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove(kAccountsKey);
  await prefs.remove(kActiveAccountKey);
  await prefs.remove(kTokenKey);
}

Future<void> _write(SharedPreferences prefs, List<AccountSession> accounts) async {
  if (accounts.isEmpty) {
    await prefs.remove(kAccountsKey);
    return;
  }
  await prefs.setString(kAccountsKey, jsonEncode(accounts.map((a) => a.toJson()).toList()));
}

/// Make one account the one in use: its id for the account list, its token for every request.
Future<void> _use(SharedPreferences prefs, AccountSession account) async {
  await prefs.setInt(kActiveAccountKey, account.userId);
  await prefs.setString(kTokenKey, account.token);
}

/// The site sends gender names in its own language (Arabic on this site), so a
/// list read straight from the API showed Arabic words in an English app. This
/// maps the site's known names to the app's own label and leaves anything else
/// exactly as the site sent it.
String genderLabel(dynamic raw) {
  final name = (raw ?? '').toString().trim();
  if (name.isEmpty) return name;
  final l = name.toLowerCase();
  // "female" contains "male", so it is tested first.
  if (l.contains('female') || name.contains('أنثى') || name.contains('انثى')) {
    return tr('Female');
  }
  if (l.contains('male') || name.contains('ذكر')) return tr('Male');
  return name;
}
