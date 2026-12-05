// Curiosity by Georgie — Brisbane 250: send-welcome-email Edge Function
//
// Fired by a Supabase Database Webhook on INSERT into public.welcome_emails
// (see supabase/welcome-email-migration.sql) — a row lands there the
// moment a participant's account actually becomes active: immediately at
// registration for an Adult, or once a Minor's parent/guardian confirms
// consent (confirm_parent_consent()). Deliberately NOT fired straight off
// participants — a plain "every insert/update" webhook can't express that
// condition, so the SQL trigger does the check and this function just
// sends to whoever shows up here.
//
// One short, one-page "getting started" email: how to navigate the site
// and log a sighting. Not legal copy — unlike notify-parent-consent, this
// one's fine to reword without checking with Sprintlaw first.
//
// Reuses the same RESEND_API_KEY secret and verified sending domain as
// every other notification function here. See the setup steps at the
// bottom of this file.

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const RESEND_API_KEY = Deno.env.get("RESEND_API_KEY");

// Same site URL / sending domain as every other notification function —
// see notify-parent-consent's own comments for the DNS/verification
// steps behind FROM_ADDRESS.
const SITE_URL = "https://curiositybygeorgie.au";
const FROM_ADDRESS = "Curiosity by Georgie <noreply@curiositybygeorgie.au>";

Deno.serve(async (req) => {
  try {
    const payload = await req.json();
    // Supabase Database Webhooks send { type, table, record, old_record }
    // for a plain HTTP-request webhook; support a bare row too, in case
    // this is ever called directly for testing.
    const row = payload.record ?? payload.new ?? payload;
    const participantKey = row.participant_key;

    if (!participantKey) {
      return json({ skipped: "no participant_key in payload" });
    }

    // anon has no SELECT on participants — service-role key only, same
    // pattern as every other lookup in this project's notification
    // functions.
    const lookupResp = await fetch(
      `${SUPABASE_URL}/rest/v1/participants?participant_key=eq.${encodeURIComponent(participantKey)}&select=display_name,email,status`,
      {
        headers: {
          apikey: SERVICE_ROLE_KEY,
          authorization: `Bearer ${SERVICE_ROLE_KEY}`,
        },
      },
    );
    const rows = await lookupResp.json();
    const participant = Array.isArray(rows) ? rows[0] : null;

    if (!participant || participant.status !== "active" || !participant.email) {
      // Shouldn't happen — the trigger only ever queues a row once
      // status is active — but bail out quietly rather than email the
      // wrong person if something changed in the moment.
      return json({ skipped: "participant not found, not active, or no email on file" });
    }

    const sent = await sendWelcomeEmail({
      to: participant.email,
      displayName: participant.display_name,
    });

    return json({ ok: true, emailed: sent, participantKey });
  } catch (err) {
    console.error("send-welcome-email failed:", err);
    return json({ ok: false, error: String(err) });
  }
});

async function sendWelcomeEmail(details: {
  to: string;
  displayName: string;
}): Promise<boolean> {
  if (!RESEND_API_KEY) {
    console.error("send-welcome-email: RESEND_API_KEY not set, skipping");
    return false;
  }
  const displayName = escapeHtml(details.displayName);
  try {
    const resp = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        "content-type": "application/json",
        authorization: `Bearer ${RESEND_API_KEY}`,
      },
      body: JSON.stringify({
        from: FROM_ADDRESS,
        to: [details.to],
        subject: `Welcome to the Brisbane Air 50, ${details.displayName}!`,
        html: welcomeEmailHtml(displayName),
      }),
    });
    if (!resp.ok) {
      console.error("send-welcome-email: Resend send failed:", resp.status, await resp.text().catch(() => ""));
      return false;
    }
    return true;
  } catch (err) {
    console.error("send-welcome-email: Resend send failed:", err);
    return false;
  }
}

function welcomeEmailHtml(displayName: string): string {
  return (
    `<p>Hi ${displayName},</p>` +
    `<p>You're in! Welcome to the Brisbane Air 50 — here's everything you need to get spotting.</p>` +
    `<h3>Log a sighting</h3>` +
    `<p>Spot and photograph one of the 50 official species, then head to ` +
    `<a href="${SITE_URL}/log-sighting.html">Log a Sighting</a>, enter your display name and PIN, ` +
    `pick the species, and upload your photo. Each sighting is checked before it counts — you'll ` +
    `see its status on your dashboard.</p>` +
    `<h3>Track your progress</h3>` +
    `<p><a href="${SITE_URL}/my-sightings.html">My Sightings</a> is your personal dashboard — every ` +
    `sighting you've logged, confirmed or still pending, and how many of the 50 you've ticked off.</p>` +
    `<h3>See how you're doing</h3>` +
    `<p>The <a href="${SITE_URL}/leaderboard.html">Leaderboard</a> ranks every participant by points ` +
    `and species confirmed. Spot all 50 and you'll join the ` +
    `<a href="${SITE_URL}/hall-of-fame.html">Hall of Fame</a>.</p>` +
    `<h3>Know the rules</h3>` +
    `<p>Worth a read before you start: <a href="${SITE_URL}/rules.html">Challenge Rules</a> covers ` +
    `what counts as a valid sighting, photo requirements, and how scoring works.</p>` +
    `<p>Good luck out there — can't wait to see what you find.</p>` +
    `<p>Yours curiously,<br>Georgie<br>Curiosity by Georgie | George Logan | curiositybygeorgie.au</p>`
  );
}

function escapeHtml(str: string): string {
  return String(str)
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#39;");
}

function json(body: unknown) {
  return new Response(JSON.stringify(body), {
    status: 200,
    headers: { "content-type": "application/json" },
  });
}

// ---------------------------------------------------------------------
// One-time setup (Supabase dashboard — not SQL):
//
// 1. Run supabase/welcome-email-migration.sql first (SQL Editor).
//
// 2. Resend sending domain — already verified for the other
//    notification functions (curiositybygeorgie.au). Nothing new to do
//    here; this function reuses the same RESEND_API_KEY secret and
//    FROM_ADDRESS.
//
// 3. Deploy this function:
//      Dashboard → Edge Functions → Deploy a new function → name it
//      "send-welcome-email" → paste this file's contents in.
//
// 4. Wire it up:
//      Dashboard → Database → Webhooks → Create a new hook
//        Table: welcome_emails   Events: Insert
//        Type: Supabase Edge Functions
//        Edge Function: send-welcome-email
//
// To test without waiting on a real registration: SQL Editor →
//   insert into public.welcome_emails (participant_key) values ('<your own participant_key>');
// — fires the webhook the same way a real signup would.
