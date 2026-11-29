/** Forwards individual Gmail messages marked TallyForward by a user-owned filter. */
function syncBankAlertsToTally() {
  const properties = PropertiesService.getScriptProperties();
  const workerURL = properties.getProperty("TALLY_WORKER_URL") || "";
  const ingestSecret = properties.getProperty("TALLY_INGEST_SECRET") || "";
  const member = properties.getProperty("TALLY_MEMBER_NAME") || "";
  if (!/^https:\/\/[a-z0-9.-]+\/v1\/ingest$/i.test(workerURL) || !ingestSecret) {
    throw new Error("Configure the HTTPS Worker URL and the ingestion secret in Script Properties.");
  }

  const labelName = "TallySynced";
  const labels = Gmail.Users.Labels.list("me").labels || [];
  const label = labels.find(item => item.name === labelName)
    || Gmail.Users.Labels.create({ name: labelName }, "me");
  const query = "label:TallyForward -label:TallySynced newer_than:7d";
  const messages = Gmail.Users.Messages.list("me", { q: query, maxResults: 25 }).messages || [];

  for (const item of messages) {
    const message = GmailApp.getMessageById(item.id);
    const subject = message.getSubject() || "";
    const body = (message.getPlainBody() || "").slice(0, 4000);
    // Never forward login and verification messages, even if a Gmail filter selected them.
    if (/\botp\b|one[- ]time (?:passcode|password|code)|verification code|security code|mã xác thực/i.test(subject + "\n" + body)) {
      Gmail.Users.Messages.modify({ addLabelIds: [label.id] }, "me", item.id);
      continue;
    }

    const res = UrlFetchApp.fetch(workerURL, {
      method: "post",
      contentType: "application/json",
      headers: { Authorization: "Bearer " + ingestSecret },
      payload: JSON.stringify({
        id: "gmail-" + message.getId(),
        subject,
        sender: message.getFrom() || "",
        body,
        member,
        receivedAt: message.getDate().toISOString(),
      }),
      followRedirects: false,
      muteHttpExceptions: true,
    });

    const status = res.getResponseCode();
    if (status < 200 || status >= 300) {
      console.error("Tally inbox rejected a message with HTTP " + status);
      continue;
    }
    Gmail.Users.Messages.modify({ addLabelIds: [label.id] }, "me", item.id);
  }
}
