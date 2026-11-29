# Tally Cloud MCP Worker

Deploy one Worker per household. It stores synced ledger records in a private SQLite Durable Object in your Cloudflare account.

## Set up your Worker

Install a current Node.js release and run `tools/deploy-mcp` from the repository root. The command deploys the Worker, installs `TALLY_SYNC_SECRET`, and writes owner credentials to a private temporary file. Enter them under **Tally → Settings → MCP & AI Assistants → Advanced → Manual Worker Credentials** and confirm the current ledger should sync to that URL. Delete the temporary file after setup. Local Mac development builds also offer in-app deployment.

For an existing deployment, update the Worker with `npm ci` and `npm run deploy` from `tools/mcp-server`. Rotate your `TALLY_SYNC_SECRET` if you shared an older setup link. Review and approve the saved connection in Tally after updating. Old URL-based connectors and legacy OAuth tokens must be reconnected.

## Connect a client

- For OAuth clients, use the `/mcp` URL and generate a short-lived six-digit pairing code in Tally. OAuth access expires after 30 days.
- Clients that work with request headers can use the `/mcp` URL and send the owner's access token as an Authorization bearer header. Cloud MCP hides salary data from assistants and defaults to read-only access.
- Use **Create one-time device invitation** to pair another Tally installation. The invitation expires after five minutes, works once, and issues that device a credential for ledger sync for up to 90 days.
- **Disconnect Cloud MCP** revokes server access before removing credentials. An owner disconnect revokes all assistant and paired device credentials. A paired device can revoke its own credential. The deployed Worker and its stored ledger remain in your Cloudflare account.

Keep the Worker account restricted to household administrators. Leave request invocation logging disabled and keep owner credentials private. Use Cloudflare’s own controls to remove a deployment and its stored data when you retire it.
