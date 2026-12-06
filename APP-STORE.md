# Hyperpik customer app on the App Store

The iOS project is ready in `ios/` (bundle id `com.hyperpik.app`, the same as Android). This file has what to paste into
App Store Connect and the steps on the Mac. Version and build come from `pubspec.yaml`, as on Android.

What was set up on Windows:

- iPhone only, portrait, iOS 15 or later (Firebase needs 15).
- Name on the home screen: **Hyperpik**. Icon drawn from the website's `app/icon.svg`, full square, no transparency.
- Location prompt text, push notifications (background mode + entitlement), the `com.hyperpik.customer` sign-in link,
  UPI apps Razorpay may open, and "no special encryption" (so App Store Connect stops asking about export compliance).
- Google Maps key read from `ios/Flutter/Maps.xcconfig`, which is kept out of git; the Mac steps below create it from
  the Android key.
- **Google sign-in is hidden on iPhone.** Apple rejects apps that offer another company's sign-in without also offering
  Sign in with Apple (App Review 4.8). iPhone customers sign in with a code by phone or email. Adding Sign in with Apple
  later brings Google back.

---

## 1. Before the Mac (in a browser)

1. **Apple Developer Program** as Hyperpik Private Limited, with the D-U-N-S number ($99/year). Wait for "enrolled".
2. **Firebase** (console.firebase.google.com, the Hyperpik project): Add app > iOS, bundle id `com.hyperpik.app`.
   Download `GoogleService-Info.plist`. Without it the app works but gets no push notifications.
3. **Push key for Firebase**: developer.apple.com > Keys > + > tick "Apple Push Notifications service (APNs)" > download
   the `.p8` (it can be downloaded only once). Firebase > Project settings > Cloud Messaging > Apple app > upload it with
   the Key ID and your Team ID.
4. **Google Maps key**: Google Cloud > APIs & Services > enable **Maps SDK for iOS**. If the key in
   `android/maps.properties` is restricted to Android apps, add the iOS bundle `com.hyperpik.app` (or make a second key
   for iOS and put it in `ios/Flutter/Maps.xcconfig`). Otherwise the address map is blank on iPhone. If
   `Maps.xcconfig` is missing altogether the app still builds, but opening the address map closes the app.
5. **App Store Connect** > My Apps > + New App: platform iOS, name **Hyperpik** (if taken: "Hyperpik: Local Shops"),
   language English (India) or English (U.S.), bundle id `com.hyperpik.app`, SKU `hyperpik-ios`.

## 2. On the Mac

```sh
# once
xcode-select --install            # if Xcode's command-line tools are missing
sudo gem install cocoapods        # or: brew install cocoapods
# Flutter: https://docs.flutter.dev/get-started/install/macos (same channel as Windows: run `flutter --version` on both)

git clone <hyperpik-customer repo> && cd hyperpik-customer
flutter pub get
# the Maps key file is not in git: make it from the example, with the key from android/maps.properties
cp ios/Flutter/Maps.xcconfig.example ios/Flutter/Maps.xcconfig
sed -i '' "s/^MAPS_API_KEY=.*/$(grep '^MAPS_API_KEY=' android/maps.properties)/" ios/Flutter/Maps.xcconfig
cd ios && pod install && cd ..
open ios/Runner.xcworkspace       # the .xcworkspace, not the .xcodeproj
```

In Xcode:

1. Drag `GoogleService-Info.plist` into **Runner** (left panel, the yellow Runner folder). Tick "Copy items if needed"
   and target **Runner**.
2. Runner target > **Signing & Capabilities**: tick "Automatically manage signing", Team = Hyperpik Private Limited.
   Check that **Push Notifications** and **Background Modes > Remote notifications** are listed (they come from the
   project; add them with + Capability if not).
3. Try it on an iPhone over USB first (select the phone, press Run): sign in, pick an address on the map, open a shop,
   reach the payment screen, allow notifications.

Upload:

```sh
flutter build ipa --release
```

Then open `build/ios/archive/Runner.xcarchive` (Xcode Organizer) > **Distribute App** > App Store Connect > Upload.
The build shows in App Store Connect > TestFlight after 10-30 minutes of processing.

## 3. App Store Connect: the listing

**Category:** Shopping (secondary: Food & Drink). **Price:** Free. **Availability:** India only (as on Play).
**Age rating:** answer No to everything: 4+.

**Subtitle** (30 chars): `Order from shops near you`

**Promotional text** (170): `Order from local shops in Hyderabad: groceries, fashion, electronics, food and more, delivered fast. Track every
order live.`

**Description:**

```
Hyperpik brings the shops near you to your phone. Order from local stores in Hyderabad and get it delivered, or book a
table, all from one app.

• Shops near you: groceries, supermarkets, fashion, mobiles and electronics, gifts, pharmacy, food and more
• Real local businesses, with their own prices and offers
• Pay securely with UPI, cards or net banking through Razorpay
• Track your order live, from accepted to delivered
• Order again in a tap from your past orders
• Save your addresses and pick the exact spot on the map
• Get notified when your order is accepted, on the way and delivered
• Help with any order from inside the app

Every order goes straight to the shop, so you support local businesses in your neighbourhood.
```

**Keywords** (100): `local shops,grocery,delivery,hyderabad,order online,supermarket,fashion,electronics,food,near me`

**Support URL:** https://hyperpik.com/contact
**Marketing URL:** https://hyperpik.com
**Privacy Policy URL:** https://hyperpik.com/privacy
**Copyright:** `2026 Hyperpik Private Limited`

**Screenshots:** 6.9" iPhone (1320 x 2868) is the only size required. Take 4-6 from the iPhone Simulator ("iPhone 16 Pro
Max") with Cmd+S: home, a shop, cart, order tracking, addresses. The marketing house style (purple card, short headline)
can be added on top afterwards.

## 4. App Privacy (the "nutrition label")

Tracking: **No**. Data collected, all **linked to the user**, none used for tracking:

| Data | Used for |
|---|---|
| Contact info: name, phone number, email | App functionality (account, delivery) |
| Location: precise | App functionality (delivery address, nearby shops) |
| Purchases: purchase history | App functionality |
| Identifiers: user ID, device ID (push token) | App functionality |
| Diagnostics: crash data | App functionality |

Card and UPI details are entered on Razorpay's screen and never reach Hyperpik, so "Financial info" is **not** collected.

## 5. Review notes (App Review Information)

Sign-in required: **Yes**. Apple's reviewers are outside India and cannot receive an Indian SMS, so give them the demo
number with its fixed test code (Supabase > Authentication > Phone > Test OTP). Check the test code has not expired
before submitting.

```
Hyperpik is a local-shopping app for Hyderabad, India. Customers order from real neighbourhood shops.

Sign in: tap Account > Sign in, choose Mobile, enter the number below and the code below.
  Number: <demo number without +91>
  Code:   <test code>

Shops deliver only inside Hyderabad. If location is allowed from outside India the home screen will show no shops
nearby: tap the location at the top and search "Banjara Hills, Hyderabad" (or deny location; the app then uses
Hyderabad).

Payments are for physical goods and services delivered by local shops, through Razorpay (UPI, cards, net banking).
The shops are real businesses: please stop at the payment screen rather than paying, or we can refund any order.

Account deletion: Account > Delete account.
```

Contact: your name, phone and email for Apple to call if they have questions.

## 6. Submit

App Store Connect > the app > iOS App 1.x > Build: pick the TestFlight build > fill the above > **Add for Review** >
**Submit**. Usually 24-48 hours. If rejected, the reason is in App Store Connect > Resolution Center; reply there or
fix and upload a new build (bump the build number in `pubspec.yaml`).

## Later

- **Sign in with Apple**, then show Google on iPhone again (needs the Apple provider switched on in Supabase Auth).
- Every release: `flutter build ipa` on the Mac with the same `pubspec.yaml` version as the Play release.
