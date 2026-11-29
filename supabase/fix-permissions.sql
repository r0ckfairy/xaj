-- Fix: "permission denied for table attendance" in the admin dashboard.
-- Safe to run on a live database: it only adds privileges, no data is changed.
-- Row Level Security still limits all of this to emails in the admins table.
grant select, insert, update, delete on people, attendance to authenticated;
grant select on admins to authenticated;
grant select on attendance_details, people_summary to authenticated;
