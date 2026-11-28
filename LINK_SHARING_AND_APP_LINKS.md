# Savannah link-first customer access

## The public link remains the main entry point

Keep sharing this same customer URL on WhatsApp, SMS, social media, and QR codes:

https://rajstev85-arch.github.io/savannah-fast-food/

Do not replace it with a raw APK link or require customers to search an app store just to browse the menu. Customers who have not installed the mobile app must continue to reach the website and place orders there.

The customer page now includes a **SHARE SAVANNAH LINK** action. On supported phones it opens the system share sheet; otherwise it attempts to copy the same public URL so the customer can paste it into WhatsApp or another app.

## How access should work

1. A person receives and opens the Savannah URL.
2. If the person has not installed Savannah, the website works normally.
3. The app stores can be linked from the website after the Android and iOS releases are approved.
4. After verified Android App Links and iOS Universal Links are configured, supported phones can open matching links directly in the installed app. Until then, the public URL reliably opens the website.

## Why verified app-link setup is a later release task

The current public site is a GitHub Pages project site under the shared host `rajstev85-arch.github.io` and the path `/savannah-fast-food/`. Verified Android App Links and iOS Universal Links require domain association files served from the host's reserved `.well-known` location, plus the final Android signing-certificate SHA-256 fingerprint and Apple's Team ID / app identifier.

Those values and hosting control are not available yet. Do not publish placeholder association files or claim that the shared GitHub Pages domain is verified. Before promising that one link opens the installed app directly, set up a Savannah-owned custom domain, serve the required association files at that domain's root, and configure the final app identifiers/signing details.

## Release checklist for the one-link experience

- Keep the website URL active and tested.
- Add official Google Play and Apple App Store links only after each app is approved.
- Keep website ordering available if the app is not installed or the store is unavailable.
- Configure Android App Links and iOS Universal Links on a Savannah-owned custom domain.
- Test shared links from WhatsApp, SMS, Facebook, and email on real Android and iPhone devices, both with and without the app installed.
