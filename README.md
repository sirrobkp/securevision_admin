# SecureVision Admin (macOS)

A small standalone macOS app for the person who confirms bank payments and activates
accounts. It replaces the admin page that used to live inside the main app.

* **Payments** – users who tapped "I've made the payment" appear here live. Check your
  bank statement for the amount and the user's reference (e.g. `SV-4F9K2A`), then press
  **Activate account**. History of approved/rejected payments is on the second tab.
* **Users** – everyone's plan, status and expiry. Search, filter, and activate / renew /
  deactivate by hand.
* A deactivated or expired user is **locked out** of the main app (there is no free plan).
* Renewing the same plan before it ends **adds 30 days on top** of the days that are left.

## One-time setup

### 1. Register the macOS app in Firebase
Firebase console → Project settings → *Add app* → Apple/macOS. Use this bundle id:

    com.securevision.securevisionAdmin

(It is `ADMIN_ORG` + the project name; change `ADMIN_ORG` in Codemagic if you want another
organisation, and register the matching id.) From the downloaded `GoogleService-Info.plist`
you need: `API_KEY`, `GOOGLE_APP_ID`, `GCM_SENDER_ID`, `PROJECT_ID` (and optionally `STORAGE_BUCKET`).

### 2. Codemagic
1. Add this repository as an app and pick the `macos-admin-app` workflow in `codemagic.yaml`.
2. Create an environment-variable group named **`firebase_admin`** (mark values *Secure*):

| Variable | From |
|---|---|
| `FIREBASE_API_KEY` | `API_KEY` |
| `FIREBASE_APP_ID` | `GOOGLE_APP_ID` |
| `FIREBASE_MESSAGING_SENDER_ID` | `GCM_SENDER_ID` |
| `FIREBASE_PROJECT_ID` | `PROJECT_ID` |
| `FIREBASE_STORAGE_BUCKET` (optional) | `STORAGE_BUCKET` |

3. Build. The artifact is `SecureVisionAdmin-macos.zip`.

Also set the Firebase versions in `pubspec.yaml` (`firebase_core`, `firebase_auth`,
`cloud_firestore`) to the **same** versions your main app uses.

### 3. Create the admin account
1. Firebase console → Authentication → *Add user* (email + password). Copy its **UID**.
2. Firestore (database **`nixx`**) → start collection **`admins`** → document id = that UID
   → add any field (for example `createdAt`). Only documents created here make an account an admin.

### 4. Deploy the security rules — do not skip
`firestore.rules.example` contains the rules that make manual activation real (users cannot write
their own `isSubscribed`, only admins can approve payments). Merge them into your existing rules,
then deploy to the `nixx` database, for example with this `firebase.json`:

    { "firestore": [ { "database": "nixx", "rules": "firestore.rules" } ] }

    firebase deploy --only firestore

Without the rules, the app still *looks* admin-only, but nothing stops a user from activating
themselves from the main app.

## Opening the app
The zip is **not signed or notarised** (same as your Kibo Trade build). On first launch,
right-click the app → **Open**, or run `xattr -dr com.apple.quarantine "SecureVision Admin.app"`.

## Things to check on the first run
* **Sign-in works and is remembered.** The build turns the macOS App Sandbox **off** because
  Firebase Auth otherwise needs a keychain entitlement that requires a real Apple team and
  provisioning profile. If you still see a keychain error, the app carries on for that session
  but won't remember the login — fix properly by adding Apple code signing in Codemagic and the
  *Keychain Sharing* entitlement.
* The Codemagic build compiles the Firebase pods. The scripts raise the macOS deployment
  target to 10.15 (Firebase's minimum); if a pod still complains, send me the log.
* Not included: the *Fire reviews* tab from the old admin page (its model file wasn't supplied,
  and fire approval is switched off in the main app anyway).
