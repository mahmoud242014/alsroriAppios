import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:http/http.dart' as http;

import '../common/config.dart';
import 'functions.dart' show getSecureHeaders, getSharedPref, sendAPIRequest;

/// The five states the site reports for a family request.
class FamilyStatus {
  static const none = 'none';
  static const pending = 'pending';
  static const approved = 'approved';
  static const rejected = 'rejected';
  static const revoked = 'revoked';
}

/// The site's family-verification state, from GET /feed/family/state.
///
/// Every field is read defensively: a missing key is the neutral value, never an exception, because
/// this state decides what a person is allowed to send and a crash here would lock the screen.
class FamilyState {
  final bool enabled;
  final String status;
  final bool verified;
  final String reason;
  final DateTime? requestedAt;
  final DateTime? decidedAt;
  final bool canRequest;

  /// The site sends this in UTC; the screen shows it in the phone's own time.
  final DateTime? nextRequestAt;
  final bool signupPromptDue;

  const FamilyState({
    this.enabled = false,
    this.status = FamilyStatus.none,
    this.verified = false,
    this.reason = '',
    this.requestedAt,
    this.decidedAt,
    this.canRequest = false,
    this.nextRequestAt,
    this.signupPromptDue = false,
  });

  static const FamilyState unknown = FamilyState();

  static bool _flag(dynamic v) {
    if (v == true) return true;
    if (v is num) return v != 0;
    final s = (v ?? '').toString().trim().toLowerCase();
    return s == '1' || s == 'true' || s == 'yes';
  }

  /// A site timestamp. A value with no zone is UTC, which is what the contract says this route
  /// sends; a value that cannot be read is null rather than a wrong date.
  static DateTime? _when(dynamic raw) {
    final s = (raw ?? '').toString().trim();
    if (s.isEmpty || s == '0' || s == 'null') return null;
    final hasZone = RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(s);
    return DateTime.tryParse(hasZone ? s : '${s.replaceFirst(' ', 'T')}Z')
        ?.toLocal();
  }

  factory FamilyState.fromJson(Map raw) {
    final status = (raw['status'] ?? '').toString().trim().toLowerCase();
    return FamilyState(
      enabled: _flag(raw['enabled']),
      status: const [
        FamilyStatus.none,
        FamilyStatus.pending,
        FamilyStatus.approved,
        FamilyStatus.rejected,
        FamilyStatus.revoked
      ].contains(status)
          ? status
          : FamilyStatus.none,
      verified: _flag(raw['verified']),
      reason: (raw['reason'] ?? '').toString().trim(),
      requestedAt: _when(raw['requested_at']),
      decidedAt: _when(raw['decided_at']),
      canRequest: _flag(raw['can_request']),
      nextRequestAt: _when(raw['next_request_at']),
      signupPromptDue: _flag(raw['signup_prompt_due']),
    );
  }

  bool get isApproved => verified || status == FamilyStatus.approved;

  /// Whether the request form may be shown at all: never asked, or refused and allowed to ask again.
  bool get canOpenForm =>
      status == FamilyStatus.none ||
      (status == FamilyStatus.rejected && canRequest) ||
      (status == FamilyStatus.revoked && canRequest);
}

/// The ID document the site accepts, and the size it accepts.
const List<String> kFamilyIdExtensions = ['jpg', 'jpeg', 'png', 'webp', 'pdf'];
const int kFamilyIdMaxBytes = 8 * 1024 * 1024;

/// Why this file cannot be sent, in the account's language, or null when it can.
/// The language the app is running in, as the site's two-letter code. easy_localization keeps the
/// current locale in intl's default, which is why this needs no BuildContext.
String appLanguageCode() {
  final raw = Intl.getCurrentLocale().replaceAll('_', '-');
  final first = raw.split('-').first.toLowerCase();
  return first.isEmpty ? 'en' : first;
}

/// Site sentences the app knows by heart, so an Arabic screen never shows an English refusal.
/// Anything not listed is shown as the site wrote it, because inventing a translation for an
/// unknown refusal would hide what the site actually said.
const Map<String, String> _knownServerSentences = {
  'Please write your name': 'اكتب اسمك الكامل',
  'Please attach your ID document': 'أرفق صورة الهوية',
  'Please attach your ID': 'أرفق صورة الهوية',
  'Family verification is not available right now': 'التحقق العائلي غير متاح حالياً',
  'You cannot send a request right now': 'لا يمكنك إرسال طلب الآن',
  'The file is too large, the limit is 8 MB': 'الملف كبير جداً، الحد الأقصى 8 ميجابايت',
  'Please upload a photo (JPG, PNG, WEBP) or a PDF':
      'ارفع صورة بصيغة JPG أو PNG أو WEBP أو ملف PDF',
  'Could not store the file, please try again': 'تعذر حفظ الملف، حاول مرة أخرى',
};

String localizeServerSentence(String raw) {
  final text = raw.trim();
  if (text.isEmpty || appLanguageCode() != 'ar') return text;
  final exact = _knownServerSentences[text];
  if (exact != null) return exact;
  // The site may end the same sentence with a period, or answer with it inside a longer line.
  // Match on the words then, so a full stop does not put an English sentence back on an Arabic
  // screen. An unrecognised refusal is still shown exactly as the site wrote it.
  final bare = text.replaceAll(RegExp(r'[.!?؟]+$'), '').trim().toLowerCase();
  for (final entry in _knownServerSentences.entries) {
    if (entry.key.toLowerCase() == bare) return entry.value;
  }
  return text;
}

Future<String?> familyIdProblem(String path) async {
  final name = path.split(RegExp(r'[/\\]')).last;
  final dot = name.lastIndexOf('.');
  final ext = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  if (!kFamilyIdExtensions.contains(ext)) {
    return tr('The ID must be a jpg, png, webp or pdf file');
  }
  final file = File(path);
  if (!await file.exists()) return tr('That file could not be read');
  if (await file.length() > kFamilyIdMaxBytes) {
    return tr('The ID file must be 8 MB or smaller');
  }
  return null;
}

/// What a write answered: the site's own sentence when it refused, ours when it never arrived.
class FamilyWriteResult {
  final bool ok;
  final String message;
  const FamilyWriteResult(this.ok, this.message);
}

/// The three routes of the family feature. Replaceable in tests.
class FamilyClient {
  const FamilyClient();

  static Map _decoded(String body) {
    try {
      final d = body.isEmpty ? null : jsonDecode(body);
      return d is Map ? d : const {};
    } catch (_) {
      return const {};
    }
  }

  static String _message(Map body, bool ok) {
    final m = (body['message'] ?? '').toString().trim();
    if (m.isNotEmpty) return localizeServerSentence(m);
    return ok
        ? tr('Request sent')
        : tr('The request did not go through. Try again');
  }

  Future<FamilyState?> state() async {
    try {
      final r = await sendAPIRequest('feed/family/state');
      final body = r['body'];
      if (r['statusCode'] == 200 && body is Map) {
        final data = body['data'];
        if (data is Map) return FamilyState.fromJson(data);
      }
    } catch (_) {}
    return null;
  }

  /// Sends the request as multipart, the file under `id_document`, in one call.
  Future<FamilyWriteResult> request({
    required String fullName,
    required String filePath,
    String message = '',
  }) async {
    try {
      final headers = getSecureHeaders();
      // The site answers in the language it is told; an empty header leaves it in English, which is
      // how an Arabic screen ended up showing the site's English sentence. Fall back to the app's
      // own locale when no language was stored.
      final storedLang =
          (await getSharedPref('x-lang') ?? '').toString().trim();
      headers['x-lang'] =
          storedLang.isNotEmpty ? storedLang : appLanguageCode();
      headers['x-auth-token'] = await getSharedPref('x-auth-token') ?? '';
      final req = http.MultipartRequest(
          'POST', Uri.parse('$apiBaseURL/feed/family/request'));
      req.headers.addAll(headers);
      final name = fullName.trim();
      // The site has read this field as `name` on other routes and as `full_name` here. Sending
      // both means a request with a typed name can never be refused for the field's name.
      req.fields['full_name'] = name;
      req.fields['name'] = name;
      if (message.trim().isNotEmpty) req.fields['message'] = message.trim();
      req.files.add(await http.MultipartFile.fromPath('id_document', filePath));
      final res = await http.Response.fromStream(await req.send());
      final body = _decoded(res.body);
      final ok = res.statusCode == 200;
      return FamilyWriteResult(ok, _message(body, ok));
    } catch (_) {
      return FamilyWriteResult(
          false, tr('The request did not go through. Try again'));
    }
  }

  /// Records a "yes" the moment the question is answered, before the person fills the form.
  ///
  /// The site keeps the answer per account and stops asking once it holds one; a "no" was always
  /// sent, a "yes" was not, which is why the question came back for anyone who did not finish the
  /// ID form.
  ///
  /// The route the site confirmed: POST /includes/ajax/users/family.php, form body `do=yes`, the
  /// member's own session and `X-Requested-With: XMLHttpRequest`, answering {"callback":""}. The
  /// app's session reaches the site's web layer as the `x-auth-token` cookie, the same way the
  /// in-app site pages sign in, so that is the cookie this call carries. A login modal or a 302
  /// means the cookie was not accepted; then the API's own family route is tried, so a build
  /// against a site that moved the answer keeps working. Recording a yes twice is harmless, and a
  /// failure here never blocks the form.
  Future<FamilyWriteResult> answerYes() async {
    final token = ((await getSharedPref('x-auth-token')) ?? '').toString();
    if (token.isNotEmpty) {
      try {
        final res = await http.post(
          Uri.parse('$apiURL/includes/ajax/users/family.php'),
          headers: {
            'X-Requested-With': 'XMLHttpRequest',
            'Cookie': 'x-auth-token=$token',
          },
          body: {'do': 'yes'},
        ).timeout(const Duration(seconds: 15), onTimeout: () => http.Response('', 0));
        final body = _decoded(res.body);
        final callback = (body['callback'] ?? '').toString();
        if (res.statusCode == 200 && !callback.contains('modal')) {
          return FamilyWriteResult(true, _message(body, true));
        }
      } catch (_) {/* fall through to the API route */}
    }
    final r = await sendAPIRequest('feed/family/yes', method: 'POST', body: {});
    var code = r['statusCode'];
    var body = r['body'];
    if (code == 404 || code == 405) {
      final again = await sendAPIRequest('feed/family/skip', method: 'POST', body: {'do': 'yes'});
      code = again['statusCode'];
      body = again['body'];
    }
    final ok = code == 200;
    return FamilyWriteResult(ok, _message(body is Map ? body : const {}, ok));
  }

  Future<FamilyWriteResult> skip() async {
    try {
      final r =
          await sendAPIRequest('feed/family/skip', method: 'POST', body: {});
      final body = r['body'];
      final ok = r['statusCode'] == 200;
      return FamilyWriteResult(ok, _message(body is Map ? body : const {}, ok));
    } catch (_) {
      return FamilyWriteResult(false, tr('The answer did not go through'));
    }
  }
}
