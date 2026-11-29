# Attendance & Registration (First Timer vs Returning)

```
public/index.html     -> Welcome page: find your name & check in, or Register / scan QR
public/register.html  -> Registration form for new people
public/admin.html     -> Admin dashboard: daily attendance, first timers, tribes, CSV export
public/config.js      -> Supabase URL + publishable key (the only file you edit)
public/style.css      -> Styling
supabase/schema.sql   -> Database, first-timer logic and security
netlify.toml          -> Tells Netlify to publish the public/ folder
```

## How it works

1. **Welcome page** (`/`) — put it on a tablet at the entrance.
   - **Returning people** type their name (or the last 4 digits of their phone), tap **This is me**, and they are checked in for today.
     Search results show only a first name, a last initial and the last 3 phone digits — never full personal data.
   - **New people** tap **Register**, or scan the **QR code** to fill in the form on their own phone.
2. **Registration** asks for: full name, phone, email (optional), gender, domicile, religion, tribe (Red / Blue / Green / Yellow),
   and "Is this your first time here?". Registering also checks the person in for today.
   If the same name + phone is already registered, they are simply checked in instead of being duplicated.
3. **Admin dashboard** (`/admin.html`) opens on an **Overview**: how many attended, first timers vs returning
   (each compared with the previous gathering), people in the database, a breakdown **by tribe** (with male / female counts per tribe), a chart of the
   **last 8 gatherings**, and the list of today's first timers with WhatsApp links.
   The **Attendance list** tab lets you pick a date to see who came, with **First timer / Returning** badges,
   visit number, tribe counts, filters and CSV export. The **All people** tab lists everyone, sorted by longest time since their last visit (follow-up list).

### Who counts as a first timer?

A person is a **first timer** on a given day if it is their **first recorded visit** **and** they answered
"Yes, first time" when registering. The question matters in the first months: the database starts empty,
so without it every long-time member would show up as a first timer on the day they first register.

People are identified by **phone number + first name**. `0812-3456-7890`, `+62 812 3456 7890` and `81234567890`
are treated as the same number, and two family members sharing one phone are kept as separate people.

"Today" follows Jakarta time (WIB).

## Setup

### 1. Database (Supabase)

1. In Supabase, open **SQL Editor -> New query**, paste the whole of `supabase/schema.sql`, click **Run**.
   > ⚠️ Upgrading from the first version: this **deletes** the old `events`, `registrations` and `people` tables
   > (and any test data in them). The `admins` table is kept.
2. If you have not done so already, add your admin email:
   ```sql
   insert into admins (email) values ('you@example.com') on conflict do nothing;
   ```
3. Create the admin login under **Authentication -> Users -> Add user** (same email, tick *Auto Confirm User*).
4. **Turn off "Allow new users to sign up"** in Authentication settings.

### 2. Website (Netlify)

The site deploys automatically from the `main` branch of this repository. `config.js` already contains the project URL
and publishable key. Never put the **secret / service_role** key in it.

## Known limitations

- Someone who changes phone number will be treated as a new person (unless they answer "No, I've been before").
- Anyone at the welcome page can check in any name they find; the admin can remove a wrong check-in with the ✕ button.
- Data can also be viewed and edited directly in Supabase **Table Editor** (`people`, `attendance`) or via the
  `attendance_details` / `people_summary` views.
- Free Supabase projects pause after 7 days without activity; log in and click *Restore* if that happens.
