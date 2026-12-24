-- The weeks people keep in their account.
--
-- Supabase Auth owns the people (auth.users). Deleting the auth user deletes their weeks. Like the
-- price book, the table has its own schema, out of reach of the Data API, and row level security with
-- no policies: only the server reads and writes it.

create schema if not exists accounts;

create table accounts.saved_weeks (
  user_id uuid not null references auth.users (id) on delete cascade,
  -- The plan's Managed Agents session. Saving a plan again (after a swap) replaces its week.
  plan_id text not null,
  -- What the plan was asked for, and its week, as the API sends them. The week is a copy, so a
  -- later change to the meal bank or a price does not move a week someone kept.
  request jsonb not null,
  week jsonb not null,
  -- The first save; saving again keeps it.
  saved_at timestamptz not null default clock_timestamp(),
  primary key (user_id, plan_id)
);

alter table accounts.saved_weeks enable row level security;
