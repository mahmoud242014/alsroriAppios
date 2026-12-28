# Google sign-in: the browser fallback (2.2.119)

The native flow answers `canceled: Account reauth failed` on two of the client's phones. The console
check ruled out configuration: both Android clients carry `site.alsrori.app` with the Play App
Signing SHA-1 `06:AA:BD:…` and the upload key `0B:C6:38:…`, the consent screen is **In production**
(External, 1/100 user cap), and Google recorded both clients as used on 28 December. So the failure
is Play Services on the device, and the answer is a path that never touches it.

The site is ready for it. This is the contract the site's agent gave on 28 December, verbatim in
substance; do not change any of these values without asking.

## 1. Start the request

`https://accounts.google.com/o/oauth2/v2/auth` with:

| parameter | value |
| --- | --- |
| `client_id` | `814933263679-cgchm2kg3hjq0duqvn7admi8t71n3q8c` (the web client) |
| `redirect_uri` | `https://alsrori.com/google-callback` — exactly this, it is the only one registered |
| `response_type` | `code` |
| `scope` | `openid email profile` |
| `code_challenge` / `code_challenge_method` | PKCE, `S256` |
| `state` | random, kept for the check in step 4 |
| `app` | `1` — appended to the authorization URL |

A custom scheme (`alsrori://oauth2redirect`) is **not** accepted as a redirect on the web client: the
console keeps Save disabled and drops it on reload. That was tried on 28 December; do not retry it.

## 2. The site answers with a redirect

The server replies `302` with an empty body to:

- success: `alsrori://oauth2redirect?code=<code>&state=<state>`
- refusal: `alsrori://oauth2redirect?state=<state>&error=access_denied`

`alsrori://` is already declared in `android/app/src/main/AndroidManifest.xml`; check the intent
filter accepts the `oauth2redirect` host before shipping.

## 3. Exchange the code on the server, not in the app

`POST https://alsrori.com/apis/php/auth/google`

```json
{"code":"<code>","code_verifier":"<verifier>","device_type":"A","device_os_version":"...","device_name":"..."}
```

- `200 {"status":"success","data":{...}}` — the same shape as `/auth/signin`, so the account is
  stored with `addAccount` exactly as the password and native-Google paths store it.
- `400 {"status":"error","message":"..."}` — show the site's own Arabic.

## 4. Rules

- The `state` must match before the exchange; a mismatch is a refusal, not a retry.
- Any `error` comes back as a plain Arabic sentence, never a code alone.
- The `redirect_uri` sent in step 1 and the one the server uses must be the same fixed value; a
  different one makes the exchange answer `400`.
- The client secret never reaches the app: the exchange happens on the site.

## What 118 already carries

`b24956f` tries the account already on the phone (`attemptLightweightAuthentication`) before the
sheet, and writes every step to `googleSignInLog`: quiet attempt, sheet answered, sheet refused with
its code and description, site refusal. The sign-in button already shows the plugin's own detail in
brackets, so a phone that fails can be read without a console.
