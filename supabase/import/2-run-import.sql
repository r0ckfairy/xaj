-- STEP 2 of 3: copy the uploaded rows into the real tables.
-- Safe to run more than once: people and visits that already exist are not duplicated.
-- Everyone in the old data is marked as "not first time", so they show as Returning.

-- 2a. People ------------------------------------------------------------
insert into people (full_name, phone, name_key, email, gender, domicile, religion, tribe, said_first_time, consent)
select distinct on (phone_n, name_key)
       name_n, phone_n, name_key,
       nullif(trim(email), ''),
       case
         when lower(trim(gender)) in ('male','m','l','laki-laki','laki laki','lk','pria','cowok') then 'Male'
         when lower(trim(gender)) in ('female','f','p','perempuan','pr','wanita','cewek')        then 'Female'
       end,
       nullif(trim(domicile), ''),
       nullif(trim(religion), ''),
       case when initcap(trim(tribe)) in ('Red','Blue','Green','Yellow') then initcap(trim(tribe)) end,
       false,   -- existing member, not a first timer
       true     -- see README: make sure you may use this old data
from (
  select i.*,
         regexp_replace(trim(i.full_name), '\s+', ' ', 'g')                 as name_n,
         normalize_phone(i.phone)                                           as phone_n,
         lower(split_part(regexp_replace(trim(i.full_name), '\s+', ' ', 'g'), ' ', 1)) as name_key
  from import_people i
) s
where length(name_n) >= 2 and phone_n ~ '^62[0-9]{8,13}$'
order by phone_n, name_key, (email is not null and trim(email) <> '') desc
-- already registered on the website? Then they are in the old records too, so not a first timer.
-- Keep what they typed on the website; only fill in fields that are still empty.
on conflict (phone, name_key) do update set
  said_first_time = false,
  email    = coalesce(people.email,    excluded.email),
  gender   = coalesce(people.gender,   excluded.gender),
  domicile = coalesce(people.domicile, excluded.domicile),
  religion = coalesce(people.religion, excluded.religion),
  tribe    = coalesce(people.tribe,    excluded.tribe);

-- 2b. Past attendance (optional) ----------------------------------------
-- dates may be 2026-11-08, 08/11/2026 or 8-11-2026 (day first)
insert into attendance (person_id, attended_on, checked_in_at, method)
select p.id, d.day, (d.day + time '10:00') at time zone 'Asia/Jakarta', 'admin'
from import_attendance a
cross join lateral (
  select case
    when trim(a.attended_on) ~ '^\d{4}-\d{1,2}-\d{1,2}$'      then to_date(trim(a.attended_on), 'YYYY-MM-DD')
    when trim(a.attended_on) ~ '^\d{1,2}[/-]\d{1,2}[/-]\d{4}$' then to_date(replace(trim(a.attended_on), '/', '-'), 'DD-MM-YYYY')
  end as day
) d
join people p
  on p.phone = normalize_phone(a.phone)
 and p.name_key = lower(split_part(regexp_replace(trim(a.full_name), '\s+', ' ', 'g'), ' ', 1))
where d.day is not null
on conflict (person_id, attended_on) do nothing;

-- 2c. Report: what could NOT be imported (fix these rows and run step 2 again)
select 'person: invalid name or phone' as problem, full_name, phone, null as attended_on
from import_people
where length(regexp_replace(trim(coalesce(full_name,'')), '\s+', ' ', 'g')) < 2
   or coalesce(normalize_phone(phone), '') !~ '^62[0-9]{8,13}$'
union all
select 'visit: person not found or bad date', a.full_name, a.phone, a.attended_on
from import_attendance a
where not exists (
  select 1 from people p
  where p.phone = normalize_phone(a.phone)
    and p.name_key = lower(split_part(regexp_replace(trim(a.full_name), '\s+', ' ', 'g'), ' ', 1)))
   or not (trim(coalesce(a.attended_on,'')) ~ '^\d{4}-\d{1,2}-\d{1,2}$'
        or trim(coalesce(a.attended_on,'')) ~ '^\d{1,2}[/-]\d{1,2}[/-]\d{4}$');
