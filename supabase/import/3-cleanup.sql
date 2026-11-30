-- STEP 3 of 3: once the import looks right, delete the staging tables and helpers.
drop table if exists import_people;
drop table if exists import_attendance;
drop function if exists import_parse_date(text, text);
drop function if exists import_yes_no(text);
