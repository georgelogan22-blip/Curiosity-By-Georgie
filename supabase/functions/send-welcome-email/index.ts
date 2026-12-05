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
  // Inline-styled (email clients don't reliably respect a <style> block
  // or external stylesheet) to match the site's own look: Fraunces for
  // display text, Public Sans for body, the site's ink/paper/accent
  // colour tokens from assets/styles.css. A simple table layout, not
  // flexbox/grid, for the same email-client-compatibility reason.
  //
  // Dark mode: George liked how his iPhone's Mail app auto-inverted the
  // first version, so rather than forcing light-only, this ships a real
  // dark palette — the site's own dark-mode tokens from assets/styles.css
  // (--ink/--paper/--paper-raised/--accent under
  // @media (prefers-color-scheme: dark)) — applied via CSS classes in a
  // <style> block, since a media query can't target an inline style
  // directly. The [data-ogsc] selectors are Gmail's own dark-mode hook
  // (Gmail strips <style> media queries in some apps but tags elements
  // with data-ogsc when the user's device is in dark mode, so the same
  // overrides are duplicated under that selector). Inline styles stay as
  // the light-mode default/fallback for any client that honours neither.
  const paper = "#f5f4ea";
  const card = "#ffffff";
  const ink = "#172621";
  const inkSoft = "#45564f";
  const accent = "#1f7a4d";
  const paperDark = "#101c18";
  const cardDark = "#16241f";
  const inkDark = "#eef2ea";
  const inkSoftDark = "#b7c4bb";
  const accentDark = "#5fd39a";
  const fontDisplay = "Fraunces, 'Iowan Old Style', Georgia, serif";
  const fontBody = "'Public Sans', -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif";
  const linkStyle = `color:${accent};font-weight:600;text-decoration:none;`;
  const h3Style = `font-family:${fontDisplay};color:${accent};font-size:18px;margin:26px 0 8px;`;
  const pStyle = `font-family:${fontBody};color:${ink};font-size:15px;line-height:1.6;margin:0 0 4px;`;

  const darkModeCss = `
    @media (prefers-color-scheme: dark) {
      .cg-bg-paper { background:${paperDark} !important; }
      .cg-bg-card { background:${cardDark} !important; }
      .cg-text-ink { color:${inkDark} !important; }
      .cg-text-ink-soft { color:${inkSoftDark} !important; }
      .cg-text-accent, .cg-text-accent a { color:${accentDark} !important; }
      .cg-link { color:${accentDark} !important; }
    }
    [data-ogsc] .cg-bg-paper { background:${paperDark} !important; }
    [data-ogsc] .cg-bg-card { background:${cardDark} !important; }
    [data-ogsc] .cg-text-ink { color:${inkDark} !important; }
    [data-ogsc] .cg-text-ink-soft { color:${inkSoftDark} !important; }
    [data-ogsc] .cg-text-accent, [data-ogsc] .cg-text-accent a { color:${accentDark} !important; }
    [data-ogsc] .cg-link { color:${accentDark} !important; }
  `;

  return (
    `<!doctype html>` +
    `<html lang="en">` +
    `<head>` +
    `<meta charset="utf-8">` +
    `<meta name="viewport" content="width=device-width, initial-scale=1.0">` +
    // Opts in to BOTH schemes (rather than "light" only) now that the
    // email ships an intentional dark palette instead of just letting a
    // client guess one.
    `<meta name="color-scheme" content="light dark">` +
    `<meta name="supported-color-schemes" content="light dark">` +
    `<style>:root{color-scheme:light dark;supported-color-schemes:light dark;}${darkModeCss}</style>` +
    `</head>` +
    `<body style="margin:0;padding:0;background:${paper};" class="cg-bg-paper">` +
    `<table role="presentation" width="100%" cellpadding="0" cellspacing="0" bgcolor="${paper}" class="cg-bg-paper" style="background:${paper};padding:32px 16px;">` +
    `<tr><td align="center">` +
    `<table role="presentation" width="100%" cellpadding="0" cellspacing="0" bgcolor="${card}" class="cg-bg-card" style="max-width:560px;background:${card};border-radius:8px;">` +
    `<tr><td style="padding:36px 40px;">` +
    `<p class="cg-text-ink" style="font-family:${fontDisplay};font-size:23px;font-weight:700;color:${ink};margin:0 0 18px;">Hi ${displayName},</p>` +
    `<p class="cg-text-ink" style="${pStyle}margin:0 0 20px;">You're in! Welcome to the Brisbane Air 50 — have a quick read below on how to navigate the ` +
    `website so you can get spotting!</p>` +
    `<h3 class="cg-text-accent" style="${h3Style}">Log a sighting</h3>` +
    `<p class="cg-text-ink" style="${pStyle}">Spot and photograph one of the 50 official species, then head to ` +
    `<a href="${SITE_URL}/log-sighting.html" class="cg-link" style="${linkStyle}">Log a Sighting</a>, enter your display name and PIN, ` +
    `pick the species, and upload your photo. Each sighting is checked before it counts. You can see ` +
    `the status of your sighting on your dashboard.</p>` +
    `<h3 class="cg-text-accent" style="${h3Style}">Track your progress</h3>` +
    `<p class="cg-text-ink" style="${pStyle}"><a href="${SITE_URL}/my-sightings.html" class="cg-link" style="${linkStyle}">My Sightings</a> is your personal dashboard. Here you ` +
    `can see every sighting you've logged, confirmed or still pending, and how many of the 50 you've ` +
    `ticked off!</p>` +
    `<h3 class="cg-text-accent" style="${h3Style}">See how you're doing against other participants</h3>` +
    `<p class="cg-text-ink" style="${pStyle}">The <a href="${SITE_URL}/leaderboard.html" class="cg-link" style="${linkStyle}">Leaderboard</a> ranks every participant by points ` +
    `and species confirmed. Spot all 50 and you'll join the ` +
    `<a href="${SITE_URL}/hall-of-fame.html" class="cg-link" style="${linkStyle}">Hall of Fame</a>!</p>` +
    `<h3 class="cg-text-accent" style="${h3Style}">Know the rules</h3>` +
    `<p class="cg-text-ink" style="${pStyle}">Worth a read before you start: <a href="${SITE_URL}/rules.html" class="cg-link" style="${linkStyle}">Challenge Rules</a> covers ` +
    `what counts as a valid sighting, photo requirements, and how scoring works.</p>` +
    `<p class="cg-text-ink" style="${pStyle}margin-top:20px;">Good luck out there, stay safe, and can't wait to hear about your discoveries!</p>` +
    `<p class="cg-text-ink" style="font-family:${fontDisplay};font-style:italic;font-size:16px;color:${ink};margin:20px 0 0;">Yours curiously,<br>Georgie</p>` +
    `<p class="cg-text-ink-soft" style="font-family:${fontBody};font-size:12px;color:${inkSoft};margin:16px 0 0;">Curiosity by Georgie | George Logan | curiositybygeorgie.au</p>` +
    `</td></tr>` +
    `</table>` +
    `</td></tr>` +
    `</table>` +
    `</body>` +
    `</html>`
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
