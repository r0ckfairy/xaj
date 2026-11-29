-- =====================================================================
-- ATTENDANCE & REGISTRATION SYSTEM  (v2: no events, daily check-in)
--
-- Run this whole file ONCE in Supabase: SQL Editor -> New query -> paste -> Run.
--
-- WARNING: this REPLACES the v1 tables (events, registrations, people).
-- Any data in them is deleted. The admins table is kept.
-- =====================================================================

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------
-- 0. Remove v1 objects
-- ---------------------------------------------------------------------
drop view     if exists registration_details cascade;
drop view     if exists people_summary cascade;
drop view     if exists attendance_details cascade;
drop function if exists register(uuid, text, text, text, text, boolean, boolean, text);
drop table    if exists registrations cascade;
drop table    if exists events cascade;
drop table    if exists attendance cascade;
drop table    if exists people cascade;

-- ---------------------------------------------------------------------
-- 1. TABLES
-- ---------------------------------------------------------------------

-- Emails allowed to open the admin dashboard
create table if not exists admins (
  email text primary key
);

-- One row = one person
create table people (
  id               uuid primary key default gen_random_uuid(),
  full_name        text not null,
  phone            text not null,          -- normalized: 628xxxxxxxxx
  name_key         text not null,          -- lower-case first name (tells apart family members sharing one phone)
  email            text,
  gender           text check (gender in ('Male', 'Female')),
  domicile         text,
  religion         text,
  tribe            text check (tribe in ('Red', 'Blue', 'Green', 'Yellow')),
  said_first_time  boolean not null default true,   -- answer to "Is this your first time here?"
  consent          boolean not null,
  created_at       timestamptz not null default now(),
  unique (phone, name_key)
);

-- One row = one person attended on one day
create table attendance (
  id             uuid primary key default gen_random_uuid(),
  person_id      uuid not null references people(id) on delete cascade,
  attended_on    date not null default ((now() at time zone 'Asia/Jakarta')::date),
  checked_in_at  timestamptz not null default now(),
  method         text not null default 'self' check (method in ('registration', 'self', 'admin')),
  unique (person_id, attended_on)
);

create index idx_att_date   on attendance(attended_on);
create index idx_att_person on attendance(person_id);
create index idx_people_name on people (lower(full_name));

-- ---------------------------------------------------------------------
-- 2. HELPERS
-- ---------------------------------------------------------------------

-- "0812-3456 789", "+62812...", "812..." -> "628123456789"
create or replace function normalize_phone(p text)
returns text language sql immutable as $$
  select case
    when d is null or d = ''  then null
    when d like '62%'         then d
    when d like '0%'          then '62' || substr(d, 2)
    when d like '8%'          then '62' || d
    else d
  end
  from (select regexp_replace(coalesce(p, ''), '\D', '', 'g') as d) s;
$$;

create or replace function jakarta_today()
returns date language sql stable as $$
  select (now() at time zone 'Asia/Jakarta')::date;
$$;

create or replace function is_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from admins
    where lower(email) = lower(coalesce(auth.jwt() ->> 'email', ''))
  );
$$;

-- ---------------------------------------------------------------------
-- 3. PUBLIC FUNCTIONS (the only way the public site touches data)
-- ---------------------------------------------------------------------

-- Search by name (min 2 letters) or last digits of phone (min 4 digits).
-- Returns only a masked name and masked phone, never full personal data.
create or replace function search_people(q text)
returns table (id uuid, display_name text, phone_hint text, tribe text, checked_in_today boolean)
language plpgsql stable security definer set search_path = public as $$
declare
  v_q      text := lower(trim(coalesce(q, '')));
  v_digits text := regexp_replace(coalesce(q, ''), '\D', '', 'g');
begin
  if length(v_digits) >= 4 and v_digits = regexp_replace(v_q, '[\s\-+]', '', 'g') then
    return query
      select p.id,
             split_part(p.full_name, ' ', 1) ||
               case when position(' ' in p.full_name) > 0
                    then ' ' || left(split_part(p.full_name, ' ', 2), 1) || '.' else '' end,
             '••••' || right(p.phone, 3),
             p.tribe,
             exists (select 1 from attendance a where a.person_id = p.id and a.attended_on = jakarta_today())
      from people p
      where p.phone like '%' || (case when v_digits like '0%'  then substr(v_digits, 2)
                                      when v_digits like '62%' then substr(v_digits, 3)
                                      else v_digits end) || '%'
      order by p.full_name limit 8;
  elsif length(v_q) >= 2 then
    return query
      select p.id,
             split_part(p.full_name, ' ', 1) ||
               case when position(' ' in p.full_name) > 0
                    then ' ' || left(split_part(p.full_name, ' ', 2), 1) || '.' else '' end,
             '••••' || right(p.phone, 3),
             p.tribe,
             exists (select 1 from attendance a where a.person_id = p.id and a.attended_on = jakarta_today())
      from people p
      where lower(p.full_name) like v_q || '%'
         or lower(p.full_name) like '% ' || v_q || '%'
      order by p.full_name limit 8;
  end if;
end;
$$;

-- Returning visitor checks in for today
create or replace function check_in(p_person_id uuid)
returns json language plpgsql security definer set search_path = public as $$
declare
  v_name text;
  v_rows int;
begin
  select split_part(full_name, ' ', 1) into v_name from people where id = p_person_id;
  if v_name is null then
    return json_build_object('status', 'error', 'message', 'Person not found.');
  end if;
  insert into attendance (person_id, method) values (p_person_id, 'self')
  on conflict (person_id, attended_on) do nothing;
  get diagnostics v_rows = row_count;
  return json_build_object('status', case when v_rows = 1 then 'ok' else 'already' end,
                           'first_name', v_name);
end;
$$;

-- New visitor registers (and is checked in for today)
create or replace function register(
  p_full_name   text,
  p_phone       text,
  p_email       text,
  p_gender      text,
  p_domicile    text,
  p_religion    text,
  p_tribe       text,
  p_first_time  boolean,
  p_consent     boolean
)
returns json language plpgsql security definer set search_path = public as $$
declare
  v_phone    text := normalize_phone(p_phone);
  v_name     text := regexp_replace(trim(coalesce(p_full_name, '')), '\s+', ' ', 'g');
  v_person   uuid;
begin
  if not coalesce(p_consent, false) then
    return json_build_object('status', 'error', 'message', 'Please agree to the data consent statement.');
  end if;
  if length(v_name) < 2 or length(v_name) > 120 then
    return json_build_object('status', 'error', 'message', 'Please enter a valid name.');
  end if;
  if v_phone is null or v_phone !~ '^62[0-9]{8,13}$' then
    return json_build_object('status', 'error', 'message', 'Please enter a valid phone number.');
  end if;
  if p_gender is not null and p_gender not in ('Male', 'Female') then
    return json_build_object('status', 'error', 'message', 'Invalid gender.');
  end if;
  if p_tribe is null or p_tribe not in ('Red', 'Blue', 'Green', 'Yellow') then
    return json_build_object('status', 'error', 'message', 'Please choose a tribe.');
  end if;

  select id into v_person from people
  where phone = v_phone and name_key = lower(split_part(v_name, ' ', 1));

  if v_person is not null then
    -- already in the database: just check them in
    insert into attendance (person_id, method) values (v_person, 'self')
    on conflict (person_id, attended_on) do nothing;
    return json_build_object('status', 'exists', 'first_name', split_part(v_name, ' ', 1));
  end if;

  insert into people (full_name, phone, name_key, email, gender, domicile, religion, tribe, said_first_time, consent)
  values (v_name, v_phone, lower(split_part(v_name, ' ', 1)),
          left(nullif(trim(p_email), ''), 200), p_gender,
          left(nullif(trim(p_domicile), ''), 100), left(nullif(trim(p_religion), ''), 50),
          p_tribe, coalesce(p_first_time, true), true)
  returning id into v_person;

  insert into attendance (person_id, method) values (v_person, 'registration');

  return json_build_object('status', 'ok', 'first_name', split_part(v_name, ' ', 1),
                           'is_first_timer', coalesce(p_first_time, true));
end;
$$;

-- ---------------------------------------------------------------------
-- 4. VIEWS FOR THE DASHBOARD
-- ---------------------------------------------------------------------
-- visit_number   = how many times this person has attended up to and including this day
-- is_first_timer = first recorded visit AND they said it was their first time
create view attendance_details
with (security_invoker = true) as
select
  a.id            as attendance_id,
  a.attended_on,
  a.checked_in_at,
  a.method,
  p.id            as person_id,
  p.full_name, p.phone, p.email, p.gender, p.domicile, p.religion, p.tribe,
  p.said_first_time,
  v.visit_number,
  (v.visit_number = 1 and p.said_first_time) as is_first_timer
from attendance a
join people p on p.id = a.person_id
cross join lateral (
  select count(*)::int as visit_number
  from attendance a2
  where a2.person_id = a.person_id and a2.attended_on <= a.attended_on
) v;

create view people_summary
with (security_invoker = true) as
select
  p.id, p.full_name, p.phone, p.email, p.gender, p.domicile, p.religion, p.tribe,
  p.created_at,
  count(a.id)::int     as total_visits,
  min(a.attended_on)   as first_visit,
  max(a.attended_on)   as last_visit
from people p
left join attendance a on a.person_id = p.id
group by p.id;

-- ---------------------------------------------------------------------
-- 5. SECURITY (Row Level Security)
--    Public : can only call search_people(), check_in(), register()
--    Admin  : can read and change everything
-- ---------------------------------------------------------------------
alter table admins     enable row level security;
alter table people     enable row level security;
alter table attendance enable row level security;

drop policy if exists "admin manage people" on people;
create policy "admin manage people" on people
  for all to authenticated using (is_admin()) with check (is_admin());

drop policy if exists "admin manage attendance" on attendance;
create policy "admin manage attendance" on attendance
  for all to authenticated using (is_admin()) with check (is_admin());

drop policy if exists "admin lihat admins" on admins;
drop policy if exists "admin read admins" on admins;
create policy "admin read admins" on admins
  for select to authenticated using (is_admin());

revoke all on function search_people(text) from public;
revoke all on function check_in(uuid) from public;
revoke all on function register(text, text, text, text, text, text, text, boolean, boolean) from public;
grant execute on function search_people(text) to anon, authenticated;
grant execute on function check_in(uuid) to anon, authenticated;
grant execute on function register(text, text, text, text, text, text, text, boolean, boolean) to anon, authenticated;
grant execute on function is_admin() to anon, authenticated;

revoke all on people, attendance, admins from anon;
revoke all on attendance_details, people_summary from anon;
-- Newer Supabase projects do not grant table access automatically, so grant it explicitly.
-- Row Level Security above still limits this to emails in the admins table.
grant select, insert, update, delete on people, attendance to authenticated;
grant select on admins to authenticated;
grant select on attendance_details, people_summary to authenticated;

-- =====================================================================
-- 6. If you have not done so yet, register your admin email (change it!)
-- =====================================================================
-- insert into admins (email) values ('you@example.com') on conflict do nothing;
