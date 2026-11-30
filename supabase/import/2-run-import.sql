-- STEP 2 of 3: copy the uploaded rows into the real tables.
-- Safe to run more than once: people and visits that already exist are not duplicated.
-- Everyone in the old data is marked as "not first time", so they show as Returning.
--
-- DATE ORDER: dates like 05/06/2004 are ambiguous. The Google Form asks for MM/DD/YYYY,
-- so 'MDY' is used below. If your spreadsheet shows dates day-first (DD/MM/YYYY),
-- replace every 'MDY' in this file with 'DMY' before running.

-- 2a. People ------------------------------------------------------------
insert into people (full_name, phone, name_key, nickname, gender, exchange_student, wag_ok, birthdate,
                    university, heard_from, semester, ethnicity, religion, tribe, email, domicile,
                    said_first_time, consent, created_at)
select distinct on (phone_n, name_key)
       name_n, phone_n, name_key,
       nullif(trim(nickname), ''),
       case
         when lower(trim(gender)) in ('male','m','l','laki-laki','laki laki','lk','pria','cowok') then 'Male'
         when lower(trim(gender)) in ('female','f','p','perempuan','pr','wanita','cewek')        then 'Female'
       end,
       import_yes_no(exchange_student),
       import_yes_no(wag),
       import_parse_date(birthdate, 'MDY'),
       nullif(trim(university), ''),
       nullif(trim(heard_from), ''),
       nullif(trim(semester), ''),
       nullif(trim(ethnicity), ''),
       nullif(trim(religion), ''),
       case when initcap(trim(tribe)) in ('Red','Blue','Green','Yellow') then initcap(trim(tribe)) end,
       nullif(trim(email), ''),
       nullif(trim(domicile), ''),
       false,   -- existing member, not a first timer
       true,    -- see README: make sure you may use this old data
       coalesce((first_response + time '12:00') at time zone 'Asia/Jakarta', now())
from (
  select t.*, min(import_parse_date(t."timestamp", 'MDY')) over (partition by phone_n, name_key) as first_response
  from (
    select i.*,
           regexp_replace(trim(i.full_name), '\s+', ' ', 'g')                 as name_n,
           normalize_phone(i.phone)                                           as phone_n,
           lower(split_part(regexp_replace(trim(i.full_name), '\s+', ' ', 'g'), ' ', 1)) as name_key
    from import_people i
  ) t
) s
where length(name_n) >= 2 and phone_n ~ '^[1-9][0-9]{7,14}$'
-- newest response wins when the same person filled in the form twice
order by phone_n, name_key, import_parse_date("timestamp", 'MDY') desc nulls last
-- already registered on the website? Then they are in the old records too, so not a first timer.
-- Keep what they typed on the website; only fill in fields that are still empty.
on conflict (phone, name_key) do update set
  said_first_time  = false,
  nickname         = coalesce(people.nickname,         excluded.nickname),
  gender           = coalesce(people.gender,           excluded.gender),
  exchange_student = coalesce(people.exchange_student, excluded.exchange_student),
  wag_ok           = coalesce(people.wag_ok,           excluded.wag_ok),
  birthdate        = coalesce(people.birthdate,        excluded.birthdate),
  university       = coalesce(people.university,       excluded.university),
  heard_from       = coalesce(people.heard_from,       excluded.heard_from),
  semester         = coalesce(people.semester,         excluded.semester),
  ethnicity        = coalesce(people.ethnicity,        excluded.ethnicity),
  religion         = coalesce(people.religion,         excluded.religion),
  tribe            = coalesce(people.tribe,            excluded.tribe),
  email            = coalesce(people.email,            excluded.email),
  domicile         = coalesce(people.domicile,         excluded.domicile),
  created_at       = least(people.created_at,          excluded.created_at);

-- 2b. Past attendance (optional) ----------------------------------------
insert into attendance (person_id, attended_on, checked_in_at, method)
select p.id, d.day, (d.day + time '19:30') at time zone 'Asia/Jakarta', 'admin'
from import_attendance a
cross join lateral (select import_parse_date(a.attended_on, 'MDY') as day) d
join people p
  on p.phone = normalize_phone(a.phone)
 and p.name_key = lower(split_part(regexp_replace(trim(a.full_name), '\s+', ' ', 'g'), ' ', 1))
where d.day is not null
on conflict (person_id, attended_on) do nothing;

-- 2c. Report: what could NOT be imported (fix these rows and run step 2 again)
select 'person: invalid name or phone' as problem, full_name, phone, null as value
from import_people
where length(regexp_replace(trim(coalesce(full_name,'')), '\s+', ' ', 'g')) < 2
   or coalesce(normalize_phone(phone), '') !~ '^[1-9][0-9]{7,14}$'
union all
select 'person: birthdate not understood (imported without it)', full_name, phone, birthdate
from import_people
where nullif(trim(birthdate), '') is not null and import_parse_date(birthdate, 'MDY') is null
union all
select 'visit: person not found', a.full_name, a.phone, a.attended_on
from import_attendance a
where not exists (
  select 1 from people p
  where p.phone = normalize_phone(a.phone)
    and p.name_key = lower(split_part(regexp_replace(trim(a.full_name), '\s+', ' ', 'g'), ' ', 1)))
union all
select 'visit: date not understood', a.full_name, a.phone, a.attended_on
from import_attendance a
where import_parse_date(a.attended_on, 'MDY') is null;
