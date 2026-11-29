-- =====================================================================
-- SISTEM REGISTRASI EVENT / IBADAH
-- Jalankan seluruh file ini SEKALI di Supabase: SQL Editor -> New query
-- -> paste -> Run.
-- =====================================================================

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------
-- 1. TABEL
-- ---------------------------------------------------------------------

-- Daftar email yang boleh membuka dashboard admin
create table if not exists admins (
  email text primary key
);

-- Satu baris = satu orang
create table if not exists people (
  id            uuid primary key default gen_random_uuid(),
  full_name     text not null,
  phone         text not null,           -- format baku: 628xxxxxxxxx
  name_key      text not null,           -- nama depan huruf kecil (pembeda anggota keluarga yg pakai 1 nomor)
  email         text,
  created_at    timestamptz not null default now(),
  unique (phone, name_key)
);

-- Satu baris = satu event / ibadah
create table if not exists events (
  id          uuid primary key default gen_random_uuid(),
  name        text not null,
  event_date  date not null,
  location    text,
  is_open     boolean not null default true,   -- false = form pendaftaran ditutup
  created_at  timestamptz not null default now()
);

-- Satu baris = satu orang mendaftar ke satu event
create table if not exists registrations (
  id                       uuid primary key default gen_random_uuid(),
  person_id                uuid not null references people(id) on delete cascade,
  event_id                 uuid not null references events(id) on delete cascade,
  registered_at            timestamptz not null default now(),
  checked_in_at            timestamptz,          -- terisi saat hadir (check-in)
  self_reported_returning  boolean not null default false, -- jawaban "pernah datang sebelumnya?"
  source                   text,                 -- tahu event dari mana
  notes                    text,
  consent                  boolean not null,
  unique (person_id, event_id)
);

create index if not exists idx_reg_event  on registrations(event_id);
create index if not exists idx_reg_person on registrations(person_id);
create index if not exists idx_events_date on events(event_date);

-- ---------------------------------------------------------------------
-- 2. FUNGSI BANTU
-- ---------------------------------------------------------------------

-- Menyeragamkan nomor: "0812-3456 789", "+62812...", "812..." -> "628123456789"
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

-- Apakah user yang login adalah admin?
create or replace function is_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from admins
    where lower(email) = lower(coalesce(auth.jwt() ->> 'email', ''))
  );
$$;

-- ---------------------------------------------------------------------
-- 3. FUNGSI PENDAFTARAN (satu-satunya pintu masuk data dari publik)
-- ---------------------------------------------------------------------
create or replace function register(
  p_event_id        uuid,
  p_full_name       text,
  p_phone           text,
  p_email           text    default null,
  p_source          text    default null,
  p_self_returning  boolean default false,
  p_consent         boolean default false,
  p_notes           text    default null
)
returns json
language plpgsql security definer set search_path = public as $$
declare
  v_phone     text := normalize_phone(p_phone);
  v_name      text := regexp_replace(trim(coalesce(p_full_name, '')), '\s+', ' ', 'g');
  v_name_key  text;
  v_person    uuid;
  v_event     events%rowtype;
  v_prior     int;
begin
  if not p_consent then
    return json_build_object('status', 'error', 'message', 'Persetujuan penggunaan data wajib dicentang.');
  end if;
  if length(v_name) < 2 or length(v_name) > 120 then
    return json_build_object('status', 'error', 'message', 'Nama tidak valid.');
  end if;
  if v_phone is null or v_phone !~ '^62[0-9]{8,13}$' then
    return json_build_object('status', 'error', 'message', 'Nomor WhatsApp tidak valid.');
  end if;

  select * into v_event from events where id = p_event_id;
  if not found or not v_event.is_open then
    return json_build_object('status', 'error', 'message', 'Pendaftaran untuk event ini sudah ditutup.');
  end if;

  v_name_key := lower(split_part(v_name, ' ', 1));

  -- cari orangnya; kalau belum ada, buat baru
  insert into people (full_name, phone, name_key, email)
  values (v_name, v_phone, v_name_key, nullif(trim(p_email), ''))
  on conflict (phone, name_key) do update
    set email = coalesce(excluded.email, people.email)
  returning id into v_person;

  -- sudah pernah daftar ke event yang sama?
  if exists (select 1 from registrations where person_id = v_person and event_id = p_event_id) then
    return json_build_object('status', 'duplicate', 'message', 'Anda sudah terdaftar di event ini.');
  end if;

  insert into registrations (person_id, event_id, self_reported_returning, source, notes, consent)
  values (v_person, p_event_id, coalesce(p_self_returning, false),
          left(nullif(trim(p_source), ''), 100), left(nullif(trim(p_notes), ''), 500), true);

  select count(*) into v_prior
  from registrations r join events e on e.id = r.event_id
  where r.person_id = v_person and e.event_date < v_event.event_date;

  return json_build_object(
    'status', 'ok',
    'first_name', split_part(v_name, ' ', 1),
    'is_first_timer', (v_prior = 0 and not coalesce(p_self_returning, false))
  );
end;
$$;

-- ---------------------------------------------------------------------
-- 4. VIEW UNTUK DASHBOARD (first timer dihitung otomatis)
-- ---------------------------------------------------------------------
-- prior_visits  = berapa event SEBELUMNYA (tanggal lebih awal) yg pernah didaftari orang ini
-- is_first_timer = belum pernah ada di database sebelumnya DAN tidak mengaku pernah datang
create or replace view registration_details
with (security_invoker = true) as
select
  r.id                    as registration_id,
  r.event_id,
  e.name                  as event_name,
  e.event_date,
  p.id                    as person_id,
  p.full_name,
  p.phone,
  p.email,
  r.source,
  r.notes,
  r.registered_at,
  r.checked_in_at,
  r.self_reported_returning,
  pv.prior_visits,
  (pv.prior_visits = 0 and not r.self_reported_returning) as is_first_timer
from registrations r
join events e on e.id = r.event_id
join people p on p.id = r.person_id
cross join lateral (
  select count(*)::int as prior_visits
  from registrations r2 join events e2 on e2.id = r2.event_id
  where r2.person_id = r.person_id and e2.event_date < e.event_date
) pv;

-- Ringkasan per orang (berguna untuk follow-up: siapa yang lama tidak datang)
create or replace view people_summary
with (security_invoker = true) as
select
  p.id, p.full_name, p.phone, p.email,
  count(r.id)::int                                  as total_registrations,
  count(r.checked_in_at)::int                       as total_attended,
  min(e.event_date)                                 as first_event_date,
  max(e.event_date) filter (where r.checked_in_at is not null) as last_attended_date
from people p
left join registrations r on r.person_id = p.id
left join events e on e.id = r.event_id
group by p.id;

-- ---------------------------------------------------------------------
-- 5. KEAMANAN (Row Level Security)
--    Publik : hanya bisa lihat event yang dibuka + memanggil register()
--    Admin  : bisa lihat & ubah semuanya
-- ---------------------------------------------------------------------
alter table admins        enable row level security;
alter table people        enable row level security;
alter table events        enable row level security;
alter table registrations enable row level security;

drop policy if exists "publik lihat event terbuka" on events;
create policy "publik lihat event terbuka" on events
  for select to anon, authenticated using (is_open or is_admin());

drop policy if exists "admin kelola event" on events;
create policy "admin kelola event" on events
  for all to authenticated using (is_admin()) with check (is_admin());

drop policy if exists "admin kelola people" on people;
create policy "admin kelola people" on people
  for all to authenticated using (is_admin()) with check (is_admin());

drop policy if exists "admin kelola registrasi" on registrations;
create policy "admin kelola registrasi" on registrations
  for all to authenticated using (is_admin()) with check (is_admin());

drop policy if exists "admin lihat admins" on admins;
create policy "admin lihat admins" on admins
  for select to authenticated using (is_admin());

revoke all on function register(uuid, text, text, text, text, boolean, boolean, text) from public;
grant execute on function register(uuid, text, text, text, text, boolean, boolean, text) to anon, authenticated;
grant execute on function is_admin() to anon, authenticated;
grant select on registration_details, people_summary to authenticated;
revoke all on registration_details, people_summary from anon;

-- =====================================================================
-- 6. LANGKAH TERAKHIR: daftarkan email admin Anda (ganti emailnya!)
-- =====================================================================
-- insert into admins (email) values ('admin@gereja-anda.org');
