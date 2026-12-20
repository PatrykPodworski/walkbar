# Can the iPhone app push walks to Garmin Connect itself?

Research for [#59](https://github.com/PatrykPodworski/walkbar/issues/59), part of the iPhone app map [#55](https://github.com/PatrykPodworski/walkbar/issues/55). Researched on 2026-12-20.

## Answer

Yes, it is practical, but only through Garmin's unofficial API, the same one garmin-cli uses.

- The push itself is small: one `POST` creates the manual activity and one `DELETE` removes the old one. Both are plain HTTPS calls with a Bearer token, so `URLSession` can make them on iOS without any extra library.
- The hard part is the sign-in. Garmin's sign-in is behind Cloudflare, has MFA, and changes without notice. The Python library tries five login strategies and copies browser TLS fingerprints to get through.
- Recommended for the iPhone: sign in on Garmin's own mobile sign-in page in a `WKWebView`, catch the service ticket, exchange it for tokens, and keep the tokens in the Keychain. The app then never stores the password. This web view flow is not tried yet; a prototype must confirm it first.
- Garmin has no official API that can create activities for a personal app. The official Personal API is read-only.
- The main risk is that Garmin changes or blocks the unofficial sign-in. It happened in March 2026 and ended the `garth` library.

Nothing in this file was tried on a device. Every claim comes from source code or documentation, cited inline.

## Sources

- garmin-cli at commit [`af5217e`](https://github.com/PatrykPodworski/garmin-cli/tree/af5217e9a107379e456fcf792bcf8f7d159f4d74) (2026-12-17). Below: `GC`.
- python-garminconnect `0.3.20` at [`3eee7a4`](https://github.com/cyberjunky/python-garminconnect/tree/3eee7a4db6c2242967aae1780b8839599ea7dcbb), the version garmin-cli's `uv.lock` pins (garmin-cli requires `garminconnect>=0.3.20` in `pyproject.toml`). Below: `PGC`. The latest release is `0.3.22` (2026-12-06); its changes to `client/` are small (a CAS ticket redaction fix, per its git log).
- Apple developer documentation, read through `developer.apple.com/tutorials/data/documentation/...json`.
- Garmin developer program pages on `developer.garmin.com`.

## 1. What garmin-cli does today

### Calls the Mac app makes

The Mac app runs two commands (`Sources/WalkbarCore/GarminPush.swift`, `Sources/Walkbar/GarminSync.swift`):

- `garmin activity create --type walking --name "Walking pad" --start "YYYY-MM-DD HH:MM" --duration <min> --distance <km> --calories <kcal>`
- `garmin activity delete <id>`, before a new push replaces an older activity of the same walk.

### Endpoints behind those commands

All API calls go to `https://connectapi.garmin.com` ([PGC `client/__init__.py` L167](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/__init__.py#L167), [`transport.py` `_resolve_url`](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/transport.py#L179-L208)).

`activity create` makes these calls ([GC `activity_create.py` L90–L117](https://github.com/PatrykPodworski/garmin-cli/blob/af5217e9a107379e456fcf792bcf8f7d159f4d74/src/garmin_cli/activity_create.py#L90-L117)):

| Purpose | Request | Needed on iOS? |
|---|---|---|
| Check the type key | `GET /activity-service/activity/activityTypes` ([PGC `base.py` L281](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/api/base.py#L281)) | No. Walkbar always sends `walking`. |
| Create the activity | `POST /activity-service/activity` with a JSON body ([PGC `activities.py` L148–L152](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/api/activities.py#L148-L152), URL at [`base.py` L280](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/api/base.py#L280)) | Yes. The answer holds `activityId`. |
| Read it back for printing | `GET /activity-service/activity/{id}`, `.../{id}/splits`, `.../{id}/hrTimeInZones` ([GC `activities.py` `activity_record`](https://github.com/PatrykPodworski/garmin-cli/blob/af5217e9a107379e456fcf792bcf8f7d159f4d74/src/garmin_cli/activities.py#L176-L194)) | No. Walkbar only needs the ID. |

The create body, as garmin-cli builds it ([GC `activity_create.py` L95–L113](https://github.com/PatrykPodworski/garmin-cli/blob/af5217e9a107379e456fcf792bcf8f7d159f4d74/src/garmin_cli/activity_create.py#L95-L113)):

```json
{
  "activityTypeDTO": {"typeKey": "walking"},
  "accessControlRuleDTO": {"typeId": 2, "typeKey": "private"},
  "timeZoneUnitDTO": {"unitKey": "Europe/Warsaw"},
  "activityName": "Walking pad",
  "metadataDTO": {"autoCalcCalories": false},
  "summaryDTO": {
    "startTimeLocal": "2026-12-20T07:00:00.000",
    "distance": 2340.0,
    "duration": 1800,
    "calories": 120
  }
}
```

Distance is in meters and duration in seconds. garmin-cli adds `calories` itself, because the library's `create_manual_activity` cannot send them ([GC L95–L97 comment](https://github.com/PatrykPodworski/garmin-cli/blob/af5217e9a107379e456fcf792bcf8f7d159f4d74/src/garmin_cli/activity_create.py#L95-L97); compare [PGC `activities.py` L154–L186](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/api/activities.py#L154-L186)).

`activity delete` first reads the activity (`GET /activity-service/activity/{id}`) to name it, then sends `DELETE /activity-service/activity/{id}` ([GC `activity_delete.py` L10–L20](https://github.com/PatrykPodworski/garmin-cli/blob/af5217e9a107379e456fcf792bcf8f7d159f4d74/src/garmin_cli/activity_delete.py#L10-L20), [PGC `activities.py` L352–L363](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/api/activities.py#L352-L363), URL at [`base.py` L326](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/api/base.py#L326)). A 404 becomes `GarminConnectNotFoundError` ([`transport.py` L274–L278](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/transport.py#L274-L278)); garmin-cli turns it into "No activity with ID", which Walkbar treats as deleted (`Sources/WalkbarCore/GarminCLI.swift`).

On every run, `Garmin.login(tokenstore)` also loads the profile and settings, for example `GET /userprofile-service/userprofile/user-settings` ([PGC `base.py` L540, L674](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/api/base.py#L540)). A Swift port does not need this for the push.

### Headers on API calls

With a DI token, each call sends `Authorization: Bearer <di_token>`, `Accept: application/json`, and headers that copy the Android Garmin Connect app: `User-Agent: GCM-Android-5.23`, `X-Garmin-User-Agent: com.garmin.android.apps.connectmobile/5.23; ...`, `X-Garmin-Client-Platform: Android`, `X-App-Ver: 10861` and others ([PGC `transport.py` L89–L102, L124–L134](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/transport.py#L89-L134), [`constants.py` L64–L68](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/constants.py#L64-L68)). I could not confirm whether Garmin rejects calls without these headers.

### Sign-in flow

`login()` tries five strategies in order; only a wrong password or an MFA request stops the chain ([PGC `sso.py` L1–L13, L154–L163](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/sso.py#L154-L163)):

1. Mobile iOS flow with `curl_cffi` (TLS fingerprint copies `safari_ios`, `safari`, `chrome120`; [`constants.py` L54](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/constants.py#L54)).
2. Mobile iOS flow with plain `requests`.
3. SSO embed widget (HTML form) with `curl_cffi`.
4. Web portal flow with `curl_cffi`, with a 10–20 s pause.
5. Web portal flow with plain `requests`.

The first strategy, which the README calls the main one ([PGC README "Authentication"](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/README.md#L612-L630)):

1. `GET https://sso.garmin.com/mobile/sso/en_US/sign-in?clientId=GCM_IOS_DARK&service=https://mobile.integration.garmin.com/gcm/ios` with an iPhone Safari user agent. The page sets cookies (`SESSION`, `__cf_bm`); without them the next step gets 429 ([`sso.py` L543–L573](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/sso.py#L543-L573), [CHANGELOG 0.3.20](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/CHANGELOG.md#L18)).
2. Wait 2–5 s, then `POST https://sso.garmin.com/mobile/api/login?clientId=GCM_IOS_DARK&locale=en-US&service=...` with JSON `{"username", "password", "rememberMe": true, "captchaToken": ""}` ([`sso.py` L455–L466, L575–L601](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/sso.py#L455-L466)).
3. The JSON answer's `responseStatus.type` is `SUCCESSFUL` (with `serviceTicketId`), `MFA_REQUIRED`, `INVALID_USERNAME_PASSWORD` or `CAPTCHA_REQUIRED` ([`sso.py` L485–L529](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/sso.py#L485-L529)). For MFA, the code goes to `POST /mobile/api/mfa/verifyCode` on the same session ([`sso.py` L905–L950](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/sso.py#L905-L950)).
4. The service ticket (`ST-...`) is exchanged at `POST https://diauth.garmin.com/di-oauth2-service/oauth/token`, form-encoded, `grant_type=https://connectapi.garmin.com/di-oauth2-service/oauth/grant/service_ticket`, with `Authorization: Basic base64("<client_id>:")`. The library tries the client IDs `GARMIN_CONNECT_MOBILE_ANDROID_DI_2025Q2`, `..._2024Q4`, `..._DI` and `GARMIN_CONNECT_MOBILE_IOS_DI` in turn ([`session.py` L189–L244](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/session.py#L189-L244), [`constants.py` L69–L78](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/constants.py#L69-L78), [`tokens.py` `_build_basic_auth`](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/tokens.py#L58-L59)). The answer holds `access_token` and `refresh_token`.
5. If the exchange fails, it falls back to a `JWT_WEB` cookie from the service URL ([`session.py` L128–L161](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/session.py#L128-L161)).
6. It checks the token with `GET /userprofile-service/socialProfile`; a 401 or 403 moves on to the next strategy ([`session.py` L87–L125](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/session.py#L87-L125)).

garmin-cli calls this with the password from the macOS Keychain (service `garmin`), from `GARMIN_PASSWORD`, or from a prompt, and asks for the MFA code in the terminal ([GC `auth.py` L116–L175](https://github.com/PatrykPodworski/garmin-cli/blob/af5217e9a107379e456fcf792bcf8f7d159f4d74/src/garmin_cli/auth.py#L116-L175)).

### Token storage and refresh

- garmin-cli writes the tokens with `client.client.dump(path)` to `~/.garminconnect/garmin_tokens.json`, or to the path in `GARMINTOKENS` ([GC `auth.py` L22–L23, L167](https://github.com/PatrykPodworski/garmin-cli/blob/af5217e9a107379e456fcf792bcf8f7d159f4d74/src/garmin_cli/auth.py#L167)).
- The file holds three fields: `di_token`, `di_refresh_token`, `di_client_id` ([PGC `tokens.py` L117–L124](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/tokens.py#L117-L124)). It is written atomically with mode `0600` in a `0700` folder ([`tokens.py` L126–L169](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/tokens.py#L126-L169)).
- Each later command loads the file and does not sign in again ([GC `auth.py` L47–L55](https://github.com/PatrykPodworski/garmin-cli/blob/af5217e9a107379e456fcf792bcf8f7d159f4d74/src/garmin_cli/auth.py#L47-L55)).
- Before each request, if the access token expires within 15 minutes (`exp - 900`), the library refreshes it: `POST` to the same diauth URL with `grant_type=refresh_token`. It keeps a new refresh token if Garmin sends one ([`tokens.py` L95–L115](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/tokens.py#L95-L115), [`session.py` L246–L279](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/session.py#L246-L279)). A 401 also triggers one refresh and one retry ([`transport.py` L231–L242](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/transport.py#L231-L242)).
- Lifetimes: the access token is a JWT. In the local token file on this Mac, `exp - iat` is about 26.5 hours, and the token's `client_id` claim is `GARMIN_CONNECT_MOBILE_ANDROID_DI_2025Q2` (read locally, claims only). The refresh token is not a JWT, so its lifetime is not visible. The README says only that a full login is needed "if the refresh token itself expires or is revoked" ([README L627–L630](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/README.md#L627-L630)). **Not confirmed:** how long the refresh token lasts.

## 2. A Swift push on iOS

### The push calls: practical

The push needs a `POST` and a `DELETE` with a JSON body and a Bearer header, plus the token refresh, which is a form `POST`. `URLSession` covers all of it. The code that builds the walk's values already exists in `GarminPush` in `WalkbarCore`, which imports only Foundation. A Swift client replaces the `Process` call with these requests and reads `activityId` from the JSON answer.

One difference: garmin-cli reads the activity type list before every create. A Swift client can skip it, because the type is always `walking`.

### The sign-in: the hard part

Porting the five Python strategies to Swift is not practical. Two of them need `curl_cffi`, a Python binding to a patched curl that copies browser TLS fingerprints. The library warns that without it, "the plain-requests fallbacks are usually blocked by Cloudflare" ([`sso.py` L164–L171](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/sso.py#L164-L171)). There is no `curl_cffi` for iOS.

Two options, with a recommendation:

**A. Sign in on Garmin's page in a `WKWebView` (recommended).**
Load `https://sso.garmin.com/mobile/sso/en_US/sign-in?clientId=GCM_IOS_DARK&service=https://mobile.integration.garmin.com/gcm/ios`. The user types the password and the MFA code on Garmin's own page, and Garmin handles any captcha. The web view runs WebKit, the same engine as Safari on iOS, which is the client the library tries to look like first (`safari_ios`). The app watches navigations with `WKNavigationDelegate.webView(_:decidePolicyFor:decisionHandler:)`, which "the web view calls ... before it attempts to load any content" ([Apple](https://developer.apple.com/documentation/webkit/wknavigationdelegate/webview(_:decidepolicyfor:decisionhandler:))). When the page navigates to the service URL with `?ticket=ST-...`, the app cancels that load, keeps the ticket, and exchanges it at diauth (step 4 above) with `URLSession`. The app never sees or stores the password.

- **Not confirmed:** that Garmin's mobile sign-in page, opened in a web view, ends by navigating to the service URL with the ticket in the query. The library suggests it: its JWT fallback loads the service URL with `?ticket=` ([`session.py` L148–L161](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/session.py#L148-L161)), and its comments describe the sign-in page as what "the app's web view" loads ([`sso.py` L544–L549](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/sso.py#L544-L549)). A prototype must check this before the spec depends on it.
- `ASWebAuthenticationSession` is a poor fit. Its callback matches a custom scheme or an `https` host and path ([Apple, `Callback.https(host:path:)`](https://developer.apple.com/documentation/authenticationservices/aswebauthenticationsession/callback/https(host:path:))), and the service URL is on Garmin's domain. **Not confirmed:** I believe an `https` callback needs an associated domain that the app owns; the Apple pages I could read did not state it.

**B. Native form, like strategy 2.**
Send the same `GET` and JSON `POST` as the mobile strategy with `URLSession`, and show a native field for the MFA code. The app must then handle the password, the MFA flow and the 429/427 answers itself. `URLSession`'s TLS fingerprint is Apple's own, not a copy, but **not confirmed:** whether Cloudflare treats it like Safari's. Use this only if option A fails.

### Where to keep the tokens

Keep the token set (`di_token`, `di_refresh_token`, `di_client_id`) as one generic-password item in the iOS Keychain.

- Apple: "The keychain is the best place to store small secrets, like passwords and cryptographic keys" ([Storing Keys in the Keychain](https://developer.apple.com/documentation/security/storing-keys-in-the-keychain)).
- Use `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`. Apple recommends it "for items that need to be accessed by background applications", and such items "do not migrate to a new device" ([Apple](https://developer.apple.com/documentation/security/ksecattraccessibleafterfirstunlockthisdeviceonly)). A push can then run while the phone is locked, after the first unlock.
- No capability is needed. Every app has a default access group, its own app ID, so "an app can always store and retrieve private keychain items" ([Sharing access to keychain items](https://developer.apple.com/documentation/security/sharing-access-to-keychain-items-among-a-collection-of-apps)). This fits the free Apple account given in #55.
- Save the new access token, and any new refresh token, after each refresh, as the library does ([`session.py` L281–L298](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/session.py#L281-L298)).

### Mac and iPhone together

Give each device its own sign-in and its own tokens. Do not copy the Mac's token file to the iPhone: the refresh can return a new refresh token ([`session.py` L276–L277](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/session.py#L276-L277)), and **not confirmed:** whether that makes the old one invalid on the other device. Which device pushes which walk is [#67](https://github.com/PatrykPodworski/walkbar/issues/67). Where the Swift client lives (shared or iOS only) is [#65](https://github.com/PatrykPodworski/walkbar/issues/65).

## 3. No official route

- **Personal API: read-only.** Garmin's Personal API gives a person "programmatic access to their own data", is "not intended for commercial applications serving multiple end users", uses a key from Garmin Connect exchanged for 24-hour OAuth2 tokens, and has no refresh tokens ([Personal API FAQ](https://developer.garmin.com/gc-developer-program/personal/personal-faq/)). Its published OpenAPI document has 26 endpoints, all `GET` (Garmin's [swagger page](https://developer.garmin.com/gc-developer-program/personal/swagger-docs/), read through the copy in [gcpapi-sync-swift `spec/endpoints.json`](https://github.com/thomascamminady/gcpapi-sync-swift/blob/main/spec/endpoints.json); I could not load the swagger page directly). It cannot create or delete an activity.
- **Business APIs.** The Developer Program lists Activity, Courses, Health, Training and Women's Health APIs for business access, through an application ([Program overview](https://developer.garmin.com/gc-developer-program/overview/)). **Not confirmed:** whether any of them accepts activities from a partner app. The overview page does not say, and the Activity API page returned 404.

## 4. Risks

| Risk | Evidence | What the app can do |
|---|---|---|
| Garmin changes the sign-in | On 2026-03-17 fresh logins started to fail with 429 ([garth #217](https://github.com/matin/garth/issues/217), [python-garminconnect #332](https://github.com/cyberjunky/python-garminconnect/issues/332)). `garth`, the library behind most clients, was deprecated on 2026-03-27 because "Garmin changed their auth flow" ([garth README](https://github.com/matin/garth), [discussion #222](https://github.com/matin/garth/discussions/222)). python-garminconnect `0.3.0` (2026-04-02) dropped garth and its old tokens ([README "Upgrading from 0.2.x"](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/README.md#L110-L122)). | Keep the sign-in in one small module. The web view flow (option A) follows Garmin's own page and needs fewer changes. |
| Garmin blocks the client | The mobile strategy got 429 on every login from April to October 2026, until `0.3.20` loaded the sign-in page first ([CHANGELOG 0.3.20](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/CHANGELOG.md#L18-L19)). Garmin also answers with a non-standard 427 and can block on the client fingerprint, not only the IP ([`sso.py` L98–L101, L464–L468](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/sso.py#L464-L468)). A 403 from the API can mean a blocked client, not a bad token ([`constants.py` L80–L86](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/constants.py#L80-L86)). | Sign in rarely: refresh tokens instead of signing in again. Treat 429/427 as "wait about an hour" (garmin-cli's advice, [GC README](https://github.com/PatrykPodworski/garmin-cli/blob/af5217e9a107379e456fcf792bcf8f7d159f4d74/README.md)). Keep walks queued until a push works. |
| The API rejects tokens | From about 2026-06-01, some tokens from the diauth exchange got 401 "Token is not active" on the API ([python-garminconnect #369](https://github.com/cyberjunky/python-garminconnect/issues/369)). | Check the token once after sign-in, as the library does. |
| The client copies another app | The library sends the iOS app's SSO client ID and the Android app's DI client IDs and headers ([`constants.py`](https://github.com/cyberjunky/python-garminconnect/blob/3eee7a4db6c2242967aae1780b8839599ea7dcbb/garminconnect/client/constants.py#L16-L78)). Garmin can retire these IDs at any time. | Keep the IDs in one place, so one change updates them. |
| Terms of use | The Personal API FAQ says "the Garmin Terms of Use prohibits commercial use of Garmin services" ([FAQ](https://developer.garmin.com/gc-developer-program/personal/personal-faq/)). **Not confirmed:** what the Terms say about unofficial clients; the [Terms page](https://www.garmin.com/en-US/legal/terms-of-use/) loads its text with JavaScript and I could not read it. | Fine for personal use now. Check again before sharing the app with others or putting it in the App Store (#55, "Not yet specified"). |
| Refresh token lifetime | Not documented (section 1). | When a refresh fails, show "Sign in to Garmin again" and keep the walks queued. |

## Open points for a prototype

1. Does Garmin's mobile sign-in page in a `WKWebView` end with a navigation to the service URL that carries `?ticket=ST-...`, with MFA on the page?
2. Does the diauth exchange accept that ticket from an iOS app, and with which client ID?
3. Do the `POST` and `DELETE` work with only the Bearer header, or do they need the `X-Garmin-*` headers too?
