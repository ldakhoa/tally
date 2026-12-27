# Release Tally

## Source publication

- Publish the clean repository snapshot when the artwork rights and MIT license are confirmed. Check the exact commit for credentials, local configuration, account details, signing material, exported backups, and files that should be excluded from the public history.
- Keep Cloudflare and App Store credentials in their respective secret stores. The public source can contain the bundle identifier and team identifier. A fork can substitute its own signing team and CloudKit container.

## Apple distribution

1. Link the intended private or public source repository to the app in Xcode Cloud. Choose the shared `Tally` scheme and a Release archive. Create or select the app record in App Store Connect for the bundle identifier.
2. In CloudKit Console, deploy the schema to Production. Confirm the production provisioning and push capabilities on the signed app. Use separate Apple Accounts and synthetic data to verify private sync, joining a share, opening the private ledger again, and changing Apple Accounts.
3. Set the App Store Connect privacy policy URL to a public copy of [the bundled policy](../Tally/Resources/PrivacyPolicy.md). Complete App Privacy answers based on the actual services and retention for the release. Configure the support URL, description, screenshots made with sample data, age rating, and export compliance answers.
4. Verify the signed iOS build in TestFlight and confirm that `PrivacyInfo.xcprivacy` is in the shipped product. Check lock-screen authentication, optional Anthropic and OpenAI consent, and the effects of clearing a ledger. Repeat with the signed Mac build if distributing on the Mac App Store. The macOS Release configuration uses App Sandbox and keeps external command and client-config automation in local developer builds.
5. Update any self-hosted Workers you intend to use with the release. Verify read-only access, token revocation, pairing expiry, the separate inbox ingestion credential, and financial-data handling using disposable test records. Rotate credentials used in older URL-based or device pairing links before reconnecting.
