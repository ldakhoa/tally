# Tally Bank Email Inbox

The inbox Worker runs in your Cloudflare account. It queues individual bank alerts sent by an authenticated HTTPS forwarder. Tally acknowledges alerts after processing them. Pending alerts expire after seven days.

## Deploy the Worker

From `tools/email-inbox`, install dependencies, sign in to Cloudflare, and deploy.

```sh
npm install
npx wrangler login
npm run deploy
npx wrangler secret put INBOX_SECRET
npx wrangler secret put INBOX_INGEST_SECRET
```

Create two separate random secrets in a password manager and paste each one when Wrangler prompts for it. The `INBOX_SECRET` is for Tally to read and acknowledge alerts. Give the forwarder only the separate `INBOX_INGEST_SECRET`.

## Configure Gmail forwarding

1. Create a Gmail label named `TallyForward` and apply it with a filter that matches the transaction alerts you want shared. Exclude statements, security notices, and verification messages.
2. Create a Google Apps Script project and enable the advanced Gmail service under **Services**. Paste `gmail-forwarder.gs` into the project.
3. In **Project Settings → Script Properties**, set `TALLY_WORKER_URL` to your Worker’s HTTPS `/v1/ingest` URL, `TALLY_INGEST_SECRET` to the write-only value, and optionally `TALLY_MEMBER_NAME` to the recipient’s household label.
4. Run `syncBankAlertsToTally` once to review the selected messages and authorize Gmail access. Add a time-based trigger for the same function if you want periodic forwarding.
5. In **Tally → Settings → Cloud Bank Email Inbox**, enter your Worker’s base HTTPS URL and the `INBOX_SECRET`. Tally parses alerts locally using Apple Intelligence when available or the built-in text parser.

Remove older Email Routing rules and thread-based Gmail triggers when upgrading. Check the Gmail filter before enabling the new trigger.
