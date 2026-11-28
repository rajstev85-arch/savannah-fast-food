# Savannah Fast Food mobile apps

This branch adds the Capacitor foundation for Android and iOS while leaving the existing GitHub Pages website and Supabase backend untouched.

## Architecture

- Existing customer website: `index.html`
- Existing staff/owner dashboard: `staff.html` (kept as a browser-based dashboard)
- Mobile customer app: Capacitor shell that bundles the customer website into `www/`
- Shared backend: the existing Supabase project and its current database/authentication functions

The mobile build does not create a second database or change order handling.

## Requirements

- Node.js 20 or newer and npm
- Android builds: Android Studio and an Android SDK
- iOS builds: macOS with Xcode and CocoaPods
- Apple App Store distribution requires an Apple Developer account.
- Google Play distribution requires a Play Console developer account.

## First-time setup

```bash
npm install
npm run mobile:prepare
npm run android:add
npm run ios:add
npm run mobile:sync
```

The Android platform can be built on a supported Windows, macOS, or Linux development machine with Android Studio/SDK installed. The iOS platform must be built and signed on macOS with Xcode.

## Open native projects

```bash
npm run android:open
npm run ios:open
```

## Important release checks

Before releasing either app:

1. Test menu loading and image rendering on real devices.
2. Test guest checkout and confirm orders reach the existing Supabase order system.
3. Verify order totals, free-delivery wording, pay-after-delivery handling, and Nyahururu delivery restrictions.
4. Verify Kenya time opening/closing behavior.
5. Review Supabase Row Level Security and never bundle a Supabase service-role key in the app.
6. Test poor connectivity, interrupted checkout, and duplicate-tap protection.
7. Create proper store screenshots, privacy disclosures, app icons, and signed release builds.
8. Submit Android and iOS builds to their respective stores for review.

## Current status

This is the mobile project foundation only. Native Android/iOS platform folders, signed packages, store submissions, and real-device testing are not created by this commit. The existing live website is not modified by this branch.
