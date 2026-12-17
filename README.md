# SecureVision Admin (macOS)

A small standalone macOS app for the person who confirms bank payments and activates
accounts. It replaces the admin page that used to live inside the main app.

* **Payments** – users who tapped "I've made the payment" appear here (the list refreshes
  every few seconds, or press *Refresh*). Check your bank statement for the amount and the
  user's reference (e.g. `SV-4F9K2A`), then press **Activate account**. The second tab keeps
  a history of approved/rejected payments.
* **Users** – everyone's plan, status and expiry. Search, filter, and activate / renew /
  deactivate by hand.
* A deactivated or expired user is **locked out** of the main app (there is no free plan).
* Renewing the same plan before it ends **adds 30 days on top** of the days that are left.
* Activating a payment and marking it approved happen in one all-or-nothing write.

## How it talks to Firebase (and why)
The app signs in and reads/writes Firestore over Firebase's plain HTTPS API, **not** the Firebase
SDK. On macOS the SDK saves its login in the keychain using an entitlement that needs real Apple
code signing (a paid developer team), and unsigned builds fail at sign-in with
"keychain error". The HTTPS route needs no keychain, no native plugins and no CocoaPods, and
uses the **same accounts and the same Firestore security rules**.

Consequences: you sign in each time the app opens (nothing is stored on the Mac), and new
payments appear within a few seconds rather than instantly.

## One-time setup

### 1. Get two values from Firebase
Firebase console → Project settings → General:
* **Project ID**
* **Web API key**

The key must be allowed to call the *Identity Toolkit* and *Cloud Firestore* APIs and must not be
limited to Android apps or to web referrers (a key restricted that way is rejected with a
"blocked"/"restricted" message). The auto-created Web API key normally works as is. If you have
restricted keys, either add those two APIs, or create a new key just for this app. If you restrict
it to an iOS/macOS bundle id, set `FIREBASE_BUNDLE_ID` to that id.

You do **not** need to register a macOS app in Firebase.

### 2. Codemagic
1. Add this repository as an app and pick the `macos-admin-app` workflow in `codemagic.yaml`.
2. Create an environment-variable group named **`firebase_admin`** (mark values *Secure*):

| Variable | Value |
|---|---|
| `FIREBASE_API_KEY` | the Web API key |
| `FIREBASE_PROJECT_ID` | the project id |
| `FIREBASE_DATABASE_ID` (optional) | defaults to `nixx` |
| `FIREBASE_BUNDLE_ID` (optional) | only if the key is bundle-id restricted |

3. Build. The artifact is `SecureVisionAdmin-macos.zip`.

### 3. Create the admin account
1. Firebase console → Authentication → *Add user* (email + password). Copy its **UID**.
2. Firestore (database **`nixx`**) → start collection **`admins`** → document id = that UID
   → add any field (for example `createdAt`). Only documents created here make an account an admin.

### 4. Deploy the security rules — do not skip
`firestore.rules.example` contains the rules that make manual activation real (users cannot write
their own `isSubscribed`; only admins can approve payments). Merge them into your existing rules,
then deploy to the `nixx` database, for example with this `firebase.json`:

    { "firestore": [ { "database": "nixx", "rules": "firestore.rules" } ] }

    firebase deploy --only firestore

Without the rules the app still *looks* admin-only, but nothing stops a user from activating
themselves from the main app. With them, a non-admin account that signs in here is shown an
"not an administrator" page and cannot read or change anything.

## Opening the app
The zip is **not signed or notarised** (same as your Kibo Trade build). On first launch,
right-click the app → **Open**, or run `xattr -dr com.apple.quarantine "SecureVision Admin.app"`.

## First-run checklist
1. Sign in with the admin account → you reach the console (not the "not an administrator" page).
2. In the main app, file a test payment → it shows under *Payments* within ~10 seconds.
3. Press *Activate account* → the phone unlocks; *History* shows it as Approved.
4. *Users* → deactivate that user → the phone locks again.

If sign-in says **Permission denied**, the rules are missing or the `admins/{uid}` document wasn't
created. If it says the **API key** is invalid or restricted, see step 1.

Not included: the *Fire reviews* tab from the old admin page (its model file wasn't supplied, and
fire approval is switched off in the main app anyway).
