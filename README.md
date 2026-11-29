# Tally

Tally is a household budget tracker for iPhone, iPad, and Mac. Track spending, income, budgets, savings goals, and installment plans. The original web prototype is in `dist/` and supports exchanging JSON backups with the native app.

## Build the native app

Open `Tally.xcodeproj` in Xcode, select the shared Tally scheme, and build for your platform. The native code is in the local Swift package under `Packages/`. An unsigned build needs no Apple developer credentials.

```sh
swift test --package-path Packages
xcodebuild -project Tally.xcodeproj -scheme Tally -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

For signed builds on your own team, set `DEVELOPMENT_TEAM`, `PRODUCT_BUNDLE_IDENTIFIER`, and `TALLY_ICLOUD_CONTAINER` to your own identifiers. Register the CloudKit container and enable CloudKit and push notifications for that App ID before using iCloud sync.

## Run the web prototype

```sh
python3 -m http.server 4173 --bind 127.0.0.1 --directory dist
```

Open `http://127.0.0.1:4173` and choose **Start tracking** to create a blank budget. The web prototype saves data in your browser. Use **Export data** and **Import backup** for portability.

Optional integrations have separate setup instructions for [Cloud MCP](tools/mcp-server/README.md) and the [bank email inbox](tools/email-inbox/README.md). See the [privacy policy](Tally/Resources/PrivacyPolicy.md) and [release instructions](docs/RELEASE.md).

## License and artwork

Tally’s source code is available under the [MIT license](LICENSE). The Tally app icons and Paws & Cream illustrations are included with permission for distribution with Tally.
