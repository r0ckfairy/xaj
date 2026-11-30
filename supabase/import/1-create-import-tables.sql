-- STEP 1 of 3: create two empty "staging" tables to upload your old data into.
-- Safe to run (also again): it does not touch people or attendance.
create table if not exists import_people (full_name text, phone text);
alter table import_people add column if not exists "timestamp"       text;
alter table import_people add column if not exists nickname          text;
alter table import_people add column if not exists gender            text;
alter table import_people add column if not exists exchange_student  text;
alter table import_people add column if not exists wag               text;
alter table import_people add column if not exists birthdate         text;
alter table import_people add column if not exists university        text;
alter table import_people add column if not exists heard_from        text;
alter table import_people add column if not exists semester          text;
alter table import_people add column if not exists ethnicity         text;
alter table import_people add column if not exists religion          text;
alter table import_people add column if not exists tribe             text;
alter table import_people add column if not exists email             text;
alter table import_people add column if not exists domicile          text;

create table if not exists import_attendance (full_name text, phone text, attended_on text);

-- keep them private (no public / API access)
alter table import_people     enable row level security;
alter table import_attendance enable row level security;
revoke all on import_people, import_attendance from anon, authenticated;

-- Date reader used by step 2. Understands 2004-05-17, and 05/17/2004 or 17/05/2004.
-- When both numbers are 12 or less (e.g. 05/06/2004) it uses p_order:
-- 'MDY' (month first, like the Google Form) or 'DMY' (day first, Indonesian style).
create or replace function import_parse_date(p text, p_order text default 'MDY')
returns date language plpgsql immutable as $$
declare
  v text := split_part(trim(coalesce(p, '')), ' ', 1);   -- drop the time part of a timestamp
  a int; b int; y int;
begin
  if v ~ '^\d{4}-\d{1,2}-\d{1,2}$' then
    return v::date;
  end if;
  if v !~ '^\d{1,2}[/.-]\d{1,2}[/.-]\d{4}$' then
    return null;
  end if;
  a := split_part(regexp_replace(v, '[.-]', '/', 'g'), '/', 1)::int;
  b := split_part(regexp_replace(v, '[.-]', '/', 'g'), '/', 2)::int;
  y := split_part(regexp_replace(v, '[.-]', '/', 'g'), '/', 3)::int;
  if a > 12 or (b <= 12 and upper(p_order) = 'DMY') then
    return make_date(y, b, a);          -- day first
  end if;
  return make_date(y, a, b);            -- month first
exception when others then
  return null;
end;
$$;

-- "Yes!", "Yes", "Y", "Ya" -> true ; "No!", "No", "N", "Tidak" -> false ; anything else -> empty
create or replace function import_yes_no(p text)
returns boolean language sql immutable as $$
  select case
    when lower(regexp_replace(trim(coalesce(p, '')), '[!.]', '', 'g')) in ('yes','y','ya','iya','true') then true
    when lower(regexp_replace(trim(coalesce(p, '')), '[!.]', '', 'g')) in ('no','n','tidak','nggak','false') then false
  end;
$$;
