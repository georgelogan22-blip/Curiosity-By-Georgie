-- Curiosity by Georgie — renumber the 4 real participants (2026-12-05)
--
-- founding_flock_rank and registration_number are each drawn from their
-- own sequence (founding_flock_seq / registration_number_seq), ticking
-- up by one on every registration and never reused once a row is
-- deleted. A round of test registrations made during development
-- consumed numbers 3 and 5–14 on both sequences before those test rows
-- were deleted, leaving the 4 real participants holding 1, 2, 4, 15
-- instead of a clean 1–4 (confirmed live via pg_get_functiondef on
-- assign_founding_flock_rank()/assign_registration_number() — both are
-- plain BEFORE INSERT triggers, nextval() on their own sequence, no
-- other logic).
--
-- George's call, 2026-12-05: close the gap now while there are only 4
-- real rows to renumber, rather than let a widening gap compound as
-- more real people register. registration_number is shown publicly on
-- the Leaderboard (search chip, "#<n>"), so the gap was visible, not
-- just internal bookkeeping.
--
-- Chronological order confirmed by the existing numbers themselves
-- (strictly increasing = actual registration order): Georgie (1st),
-- Coni (2nd), Keira (3rd real registrant, was number 4), Keirajh12
-- (4th real registrant, was number 15).
--
-- Safe to re-run — every update sets an explicit value, and the
-- sequence restarts are idempotent.

update public.participants set founding_flock_rank = 1, registration_number = 1 where participant_key = 'georgie';
update public.participants set founding_flock_rank = 2, registration_number = 2 where participant_key = 'coni';
update public.participants set founding_flock_rank = 3, registration_number = 3 where participant_key = 'keira';
update public.participants set founding_flock_rank = 4, registration_number = 4 where participant_key = 'keirajh12';

-- Next real registration gets 5 on both, not back up in the teens.
alter sequence public.founding_flock_seq restart with 5;
alter sequence public.registration_number_seq restart with 5;

-- ---------------------------------------------------------------------
-- Sanity check after running:
--   select display_name, participant_key, registration_number, founding_flock_rank
--   from public.participants order by registration_number;
-- -- should show Georgie=1, Coni=2, Keira=3, Keirajh12=4, nothing else.
-- ---------------------------------------------------------------------
