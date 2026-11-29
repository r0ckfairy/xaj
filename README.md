# Sistem Registrasi Event (First Timer vs Returning)

Isi folder:

```
supabase/schema.sql   -> database: tabel, logika first timer, keamanan
public/index.html     -> form pendaftaran (untuk publik)
public/admin.html     -> dashboard admin: statistik, check-in, ekspor CSV, follow-up
public/config.js      -> SATU-SATUNYA file yang perlu Anda edit
public/style.css      -> tampilan
```

Biaya: Rp0 (pakai paket gratis Supabase + Netlify/Vercel), cukup untuk ribuan orang.

---

## Langkah 1: Buat database di Supabase (±10 menit)

1. Daftar di **https://supabase.com**, lalu klik **New project**. Pilih region **Southeast Asia (Singapore)** dan simpan password database-nya.
2. Setelah project siap, buka menu **SQL Editor**, lalu **New query**.
3. Buka file `supabase/schema.sql`, salin **semua** isinya, tempel, lalu klik **Run**. Harus muncul "Success".
4. Masih di SQL Editor, daftarkan email admin (ganti dengan email Anda), lalu Run:
   ```sql
   insert into admins (email) values ('emailanda@gmail.com');
   ```
   Admin lain bisa ditambahkan dengan cara yang sama.
5. Buat akun login admin: buka **Authentication**, lalu **Users**, lalu **Add user** dan pilih **Create new user**. Isi email yang sama dengan langkah 4, buat password, dan centang **Auto Confirm User**.
6. **Penting.** Buka **Authentication**, lalu **Sign In / Providers** (atau **Settings**), dan **matikan "Allow new users to sign up"**. Dengan begitu tidak ada orang asing yang bisa membuat akun sendiri.

## Langkah 2: Hubungkan web ke database

1. Di Supabase, buka **Project Settings**, lalu **API** (atau **Data API**/**API Keys**).
2. Salin **Project URL** dan **anon public key**.
3. Buka `public/config.js` dan tempel keduanya. Isi juga `ORG_NAME`.

> ⚠️ Yang dipakai adalah **anon** key. Jangan pernah memakai **service_role** key di web.

## Langkah 3: Online-kan web (±5 menit)

Cara termudah tanpa coding:

1. Buka **https://app.netlify.com/drop**.
2. Seret folder **`public`** ke halaman itu.
3. Selesai. Anda akan mendapat alamat seperti `https://nama-acak.netlify.app`.
   - Form pendaftaran: `https://.../index.html`
   - Dashboard admin: `https://.../admin.html`
   - Buat akun Netlify gratis supaya situsnya permanen dan namanya bisa diganti.

Kalau nanti `config.js` diubah, seret ulang folder `public`.

## Langkah 4: Pakai

1. Buka `admin.html`, login, klik **+ Event baru**, isi nama dan tanggal, lalu simpan.
2. Klik **Salin link form**. Link itu khusus untuk event tersebut. Bagikan lewat WA/IG, atau jadikan QR code (misalnya di qr-code-generator.com) untuk dipasang di pintu masuk.
3. **Di hari H:** buka dashboard di HP/tablet petugas, ketik nama atau nomor di kolom cari, lalu klik **Check-in**.
4. Sesudah acara: pakai filter **First timer saja** lalu **Ekspor CSV** untuk tim follow-up. Tombol nomor WA bisa diklik dan langsung membuka chat.
5. Tab **Semua orang** diurutkan dari yang paling lama tidak hadir, jadi bisa dipakai sebagai daftar orang yang perlu disapa lagi.

---

## Cara sistem menentukan First Timer

- Setiap orang dikenali dari **nomor WA (dibakukan ke format 628…) + nama depan**.
  - `0812-3456-7890`, `+62 812 3456 7890`, dan `81234567890` dianggap nomor yang sama.
  - Suami-istri yang memakai satu nomor tetap tercatat sebagai dua orang, karena nama depannya beda.
- **First timer** = orang yang belum pernah terdaftar di event dengan tanggal lebih awal **dan** menjawab "Belum, ini pertama kali".
- Pertanyaan "Pernah datang sebelumnya?" penting **di bulan-bulan awal**: database masih kosong, jadi tanpa pertanyaan ini semua jemaat lama akan terbaca sebagai first timer.

## Keterbatasan yang perlu Anda tahu

- Orang yang ganti nomor WA akan tercatat sebagai orang baru, kecuali dia menjawab "Sudah pernah".
- Kalau nama depannya ditulis berbeda ("Budi" lalu "Bud"), sistem membuat dua catatan. Admin bisa merapikannya di Supabase, lewat **Table Editor**.
- Seluruh data bisa dilihat, diedit, dan diekspor langsung di Supabase lewat **Table Editor** (`people`, `events`, `registrations`), atau lewat view `registration_details` yang sudah memuat kolom `is_first_timer`.
- Proyek gratis Supabase akan **dijeda kalau tidak dipakai 7 hari**. Cukup login dan klik "Restore". Kalau dipakai tiap minggu, tidak masalah.
