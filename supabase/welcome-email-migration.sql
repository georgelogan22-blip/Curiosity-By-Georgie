-- Curiosity by Georgie — Brisbane 250: welcome email (new feature)
--
-- George's ask, 2026-11-28: a short, one-page "getting started" email
-- sent automatically to every new participant once their account is
-- actually live — Adults immediately on registration, Minors only once
-- their parent/guardian confirms consent (register_participant() creates
-- a Minor with status = 'pending_consent'; confirm_parent_consent() is
-- what flips it to 'active' — see parent-consent-migration.sql). No
-- email should go out for a registration that's still waiting on
-- consent, or one that never ends up consented to.
--
-- Same trigger -> queue-table -> Database Webhook -> Edge Function ->
-- Resend pattern already used elsewhere in this schema (sync_air50_
-- completion() inserting into air50_completions, which a Database
-- Webhook on INSERT then hands to notify-air50-completion) — a plain
-- Database Webhook configured on "every insert/update to participants"
-- can't express "only when status just became active", so the
-- conditional check happens here in SQL, and the webhook only ever sees
-- a plain INSERT into a dedicated queue table.
--
-- Safe to re-run — create table if not exists, create or replace
-- function, drop-then-create trigger.
--
-- After running this (SQL Editor), two manual dashboard steps, same as
-- every other notification Edge Function in this project:
--   1. Edge Functions -> Deploy a new function -> name it
--      "send-welcome-email" -> paste in the contents of
--      supabase/functions/send-welcome-email/index.ts
--   2. Database -> Webhooks -> Create a new hook
--        Table: welcome_emails   Events: Insert
--        Type: Supabase Edge Functions
--        Edge Function: send-welcome-email
--
-- Worth testing on yourself before any real participant can trigger it
-- for real — once both dashboard steps above are done, run in the SQL
-- Editor:
--   insert into public.welcome_emails (participant_key) values ('<your own participant_key>');
-- and check the inbox on file for that account. participant_key is just
-- your display name, lowercased — see participants in the Table Editor
-- if you're not sure of the exact value.

create table if not exists public.welcome_emails (
  participant_key text primary key references public.participants(participant_key),
  queued_at timestamptz not null default now()
);

-- No anon/authenticated access needed or granted — this table is only
-- ever written to by the trigger below (running as the function's
-- owner) and read by the Edge Function via the service-role key, same
-- as consent_requests and pin_resets.

create or replace function public.trg_queue_welcome_email()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
begin
  if new.status = 'active'
     and (tg_op = 'INSERT' or old.status is distinct from 'active') then
    insert into public.welcome_emails (participant_key)
    values (new.participant_key)
    on conflict (participant_key) do nothing;
  end if;
  return new;
end;
$function$;

drop trigger if exists participants_queue_welcome_email on public.participants;
create trigger participants_queue_welcome_email
  after insert or update on public.participants
  for each row
  execute function public.trg_queue_welcome_email();

-- ---------------------------------------------------------------------
-- Sanity checks after running:
--   select * from public.welcome_emails order by queued_at desc limit 5;
--   -- after wiring the webhook + deploying the function, test with:
--   -- insert into public.welcome_emails (participant_key) values ('<your own participant_key>');
-- ---------------------------------------------------------------------
