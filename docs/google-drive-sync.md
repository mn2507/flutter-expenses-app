# The web app and Google Drive sync

## How it works

- Every device keeps its own full copy and works without a connection.
- Once signed in, each device writes one file to the app's hidden folder in the user's own Google Drive, and reads the
  files of the other devices. The app cannot see anything else in the Drive. Receipt photos are separate files.
- Entries added on two devices are all kept. When the same entry was changed on both, the later change wins.
- Changes go up after 2 seconds. Other devices look for them when opened and every minute while in view.
- The lock, light or dark look, reminders and hidden amounts stay with each device. Other settings follow the user.
- Bills are not shared with friends yet: this links one person's own devices.

Logging in and out:

- The first screen asks for the Google account. Someone who used the app before goes straight to their entries; only an
  account without any is asked for a currency. Without a connection it says so, rather than starting afresh.
- Entries made without an account are added to the one chosen, after asking.
- Logging out first saves what is new, and warns when it can't. Then it removes the entries, photos, widget content,
  reminders and the lock from the device. The copy in Google Drive stays. In a browser it needs a connection, because
  only the server can remove the cookie.
- It does not take back the app's access at Google, which would log out the user's other devices too.
- In the browser, the app's other open tabs start again, so none of them keeps showing or saving what was removed.
- Nothing syncs while the access belongs to another Google account than the one logged in here. The app asks to log in again instead.

In a browser, Google gives a page access for one hour at a time. `server/` hosts the web app on Cloudflare Workers and
renews that access. It has no database: the permission is in an encrypted cookie in the user's browser, and entries go
straight between the browser and Google Drive. It also passes on problem reports, see the README.

With the app lock on, the web app is locked with a passkey (WebAuthn with its `prf` extension, see `web/lock.js`):

- The passkey gives a secret that is stored nowhere. One key from it encrypts the entries and photos in the browser. The
  other goes along with each request to `/auth/token`, and the session cookie does not work without it.
- It locks when the page is opened, after 30 seconds out of view, and fully after 5 minutes without input: the page then
  loads again, which forgets the keys.
- It does not protect against someone who can use the Google account in the same browser, or against harmful software or
  extensions while the app is unlocked. The internal ids of records stay readable.
- Without the passkey the browser's copy is lost. "Can't unlock?" clears it, and signing in brings back what was synced.
- Browsers whose passkeys have no `prf` cannot turn it on.

Any script on `whalespend.mutwo.dev` can do what the app can, so nothing else should be served from that address without
the same care.

If a user removes the app's access or its hidden data in their Google Drive settings, the copy in Drive is gone. The
copies on their devices stay.

## Setting it up, once

Google ties sign-in to three things, so they should not change:

- the web address, `whalespend.mutwo.dev`, set in `server/cloudflare.config.ts`
- the app id, `com.whalespend.app`
- the permanent Android signing key. It is not in git. Put `whalespend.jks` and `key.properties` in `android/` before
  building. SHA-1: `37:FB:61:A2:A9:2F:63:EA:46:33:00:59:2D:90:0C:B9:07:60:EF:80`. If Google Play signs the app, add an
  Android client for the SHA-1 it shows as well.

1. **Google Cloud project.** Create one at [console.cloud.google.com](https://console.cloud.google.com), with no billing
   account, and enable the **Google Drive API**.
2. **Consent screen.** Under Google Auth Platform, choose **External**. Under Branding, give the home page
   `https://whalespend.mutwo.dev`, the privacy policy `https://whalespend.mutwo.dev/privacy` and the authorized domain
   `mutwo.dev`. Under Data access, add the scope
   `https://www.googleapis.com/auth/drive.appdata`. Then **publish** the app: while it is in testing, Google ends every
   sign-in after 7 days.
3. **Web client.** Create an OAuth client of type *Web application* with the redirect address
   `https://whalespend.mutwo.dev/auth/callback` (and `http://localhost:8787/auth/callback` to try it locally).
4. **Android client.** Create an OAuth client of type *Android* with the app id and SHA-1 above.
   Nothing from it goes into the app.
5. **iPhone client.** Create one of type *iOS* and follow the
   [google_sign_in_ios setup](https://pub.dev/packages/google_sign_in_ios) for `Info.plist`.

All clients must be in the same Google Cloud project, or phone and web get separate hidden folders.

## Putting the web app online

Needs Node.js 22.19 or newer, Flutter and the Cloudflare account that has `mutwo.dev`.

Every address under `mutwo.dev` asks for a Cloudflare Access login. Before other people can use the app, add an Access
application for `whalespend.mutwo.dev` with a **Bypass** policy for **Everyone**.

The website updates by itself when something is merged into `main` (`.github/workflows/publish-website.yml`). Changes
that only touch notes or the phone projects are skipped; **Run workflow** on the
[Publish website page](https://github.com/mn2507/flutter-expenses-app/actions/workflows/publish-website.yml) publishes
`main` as it is.

It needs two secrets in the repository's `website`
[environment](https://github.com/mn2507/flutter-expenses-app/settings/environments), which only the `main` branch may
use. Keep them there and not in the repository's own secrets, which every branch can read:

- `CLOUDFLARE_API_TOKEN`: an account API token with **Specified Workers**, `whalespend`, **Editor**, and nothing else.
  If the web address ever changes, it also needs **Workers Routes** write access to that domain for that one deploy.
- `CLOUDFLARE_ACCOUNT_ID`: the account that has `mutwo.dev`.

By hand:

```sh
cd server
npm install
npx cf auth login
npm run deploy    # builds the web app and puts it online
```

The Worker needs three secrets: `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET` from the web client, and
`COOKIE_SECRET`, any long random text. Give them on the first deploy with `npx cf deploy --secrets-file <file>`.

To try it locally, copy `.env.example` to `.env.local`, fill it in, then run `npm run web` and `npm run dev`.

## Building the phone apps with sync

Add `--dart-define=GOOGLE_SYNC=true` to `flutter build apk` or `flutter build ios`. Without it the app has no sign-in and
everything stays on the device.
