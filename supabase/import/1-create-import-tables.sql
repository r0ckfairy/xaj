-- STEP 1 of 3: create two empty "staging" tables to upload your old data into.
-- Safe to run: it does not touch people or attendance.
create table if not exists import_people (
  full_name text, phone text, email text, gender text,
  domicile text, religion text, tribe text
);
create table if not exists import_attendance (
  full_name text, phone text, attended_on text
);
-- keep them private (no public / API access)
alter table import_people     enable row level security;
alter table import_attendance enable row level security;
revoke all on import_people, import_attendance from anon, authenticated;
