# SplitYuk — End-to-End Pipeline & Glossary

Menelusuri satu request dari jari pengguna sampai ke disk dan kembali lagi, sambil menjelaskan setiap istilah yang dilewati.

Baca berurutan: tiap bagian memakai istilah yang sudah dijelaskan di bagian sebelumnya.

---

## Peta besar

```
 ┌──────────────────────────────────────────────────────────┐
 │  PERANGKAT PENGGUNA (iPhone)                             │
 │                                                          │
 │  SwiftUI View  →  ViewModel  →  FeatureClient            │
 │                                     │                    │
 │                                APIClient (actor)         │
 │                                     │                    │
 │                              Keychain (token)            │
 └─────────────────────────────────────┼────────────────────┘
                                       │
                              HTTPS · JSON · Bearer JWT
                                       │
 ┌─────────────────────────────────────┼────────────────────┐
 │  RAILWAY (container Docker)         ▼                    │
 │                                                          │
 │  Vapor HTTP Server (SwiftNIO event loop)                 │
 │        │                                                 │
 │   MIDDLEWARE  →  FileMiddleware                          │
 │                  APIErrorMiddleware                      │
 │                  AccessTokenAuthenticator  ← JWT dicek   │
 │                  guardMiddleware                         │
 │        │                                                 │
 │   ROUTER  →  /api/v1/...                                 │
 │        │                                                 │
 │   CONTROLLER   (tipis: request → service → DTO)          │
 │        │                                                 │
 │   SERVICE      (logika bisnis + aturan uang)             │
 │        │                                                 │
 │   ORM (Fluent) →  SQL                                    │
 └────────┼─────────────────────────────────────────────────┘
          │                              ┌──────────────┐
          ▼                              │  REDIS       │
   ┌─────────────┐                       │  antrean job │
   │ PostgreSQL  │                       └──────────────┘
   │   (Neon)    │
   └─────────────┘
```

---

# BAGIAN 1 — Istilah dasar

### Client dan Server

**Client** — yang meminta. Di sini: app iPhone.
**Server** — yang melayani. Di sini: proses Vapor di Railway.

Keduanya tidak berbagi memori. Satu-satunya penghubung adalah pesan lewat jaringan.

### HTTP dan HTTPS

**HTTP** (HyperText Transfer Protocol) — aturan format pesan antara client dan server. Tiap pesan punya **method** (GET, POST, PATCH, DELETE), **path** (`/api/v1/expenses`), **header** (data tentang pesan), dan kadang **body** (isi pesan).

**HTTPS** — HTTP yang dibungkus enkripsi TLS. Penting karena token autentikasi dikirim di header; tanpa enkripsi siapa pun yang menyadap jaringan bisa mencurinya.

### REST API

**API** (Application Programming Interface) — kontrak: apa yang boleh diminta, dan apa bentuk jawabannya.

**REST** — gaya penyusunan API di mana URL mewakili **sumber daya** (resource) dan method HTTP mewakili **aksi**:

| Method | Path | Arti |
|---|---|---|
| `GET` | `/api/v1/expenses/{id}` | ambil satu bill |
| `POST` | `/api/v1/expenses` | buat bill baru |
| `PATCH` | `/api/v1/expenses/{id}` | ubah sebagian |
| `DELETE` | `/api/v1/groups/{id}` | hapus grup |

`/api/v1/` di depan adalah **versioning** — kalau nanti kontraknya berubah total, `v2` bisa hidup berdampingan dengan `v1` supaya app lama tidak langsung rusak.

### JSON

Format teks untuk mengirim data terstruktur. Body request dan response di sistem ini semuanya JSON.

```json
{ "title": "Dinner", "subtotal": 150000, "groupId": null }
```

Perhatikan `150000` — itu **rupiah penuh sebagai bilangan bulat**, bukan `150000.00`. Alasannya di Bagian 6.

### Status code

Angka di respons yang memberi tahu hasilnya:

| Kode | Arti | Contoh di sistem ini |
|---|---|---|
| `200` | berhasil | detail bill berhasil diambil |
| `201` | berhasil dibuat | bill baru tersimpan |
| `400` | request salah | subtotal negatif |
| `401` | belum/tidak terautentikasi | token kedaluwarsa |
| `403` | terautentikasi tapi tidak berhak | bukan anggota grup itu |
| `404` | tidak ditemukan | id bill tidak ada |
| `429` | terlalu sering | rate limit login |
| `500` | server bermasalah | bug |

Membedakan `401` dan `403` itu penting: `401` artinya "buktikan siapa kamu", `403` artinya "sudah tahu siapa kamu, tapi tidak boleh".

---

# BAGIAN 2 — Sisi client

### SwiftUI View

Lapisan yang digambar di layar. Bersifat **deklaratif**: kode mendeskripsikan *tampilan seharusnya seperti apa untuk state saat ini*, bukan *langkah mengubah tampilan*. Saat state berubah, SwiftUI menghitung ulang sendiri.

View di sistem ini tidak pernah memanggil jaringan.

### ViewModel

Pemegang state dan logika satu layar. Ditandai `@Observable` — makro yang membuat SwiftUI otomatis menggambar ulang saat propertinya berubah.

Alasan memisahkannya dari View: **bisa diuji**. `ManualExpenseViewModel` diuji tanpa menggambar apa pun di layar.

### FeatureClient

Protokol per domain — `ExpenseClient`, `GroupClient`, `FriendshipClient`, `MeClient`.

**Protokol** (di bahasa lain: *interface*) adalah daftar kemampuan tanpa implementasi. Karena ViewModel bergantung pada protokol, bukan pada kelas jaringan yang konkret, test bisa menyuntikkan **mock** — implementasi palsu yang mengembalikan data tetap. Ini disebut **dependency injection**.

### APIClient — dan kenapa ia `actor`

Satu-satunya pintu keluar ke jaringan.

**Actor** adalah tipe Swift yang menjamin hanya satu tugas mengakses state-nya pada satu waktu. Compiler yang menegakkan, bukan disiplin programmer.

Kenapa penting di sini: bayangkan tiga layar memuat data bersamaan, ketiganya kena `401`. Tanpa perlindungan, ketiganya akan memicu refresh token serentak — dua di antaranya memakai refresh token yang sudah dipakai dan gagal, lalu pengguna terlempar keluar tanpa sebab. Actor mencegah kondisi itu.

Ini bagian dari **strict concurrency** Swift 6 mode `complete`: potensi **data race** — dua bagian kode menyentuh data yang sama bersamaan — menjadi **error kompilasi**, bukan bug yang muncul acak di tangan pengguna.

### Keychain

Penyimpanan terenkripsi milik sistem operasi untuk data rahasia. Token disimpan di sini, bukan di `UserDefaults` (yang berupa file biasa).

---

# BAGIAN 3 — Autentikasi

### Authentication vs Authorization

Dua hal berbeda yang namanya mirip:

- **Authentication** (autentikasi) — *siapa kamu?* Membuktikan identitas. Menghasilkan `401` kalau gagal.
- **Authorization** (otorisasi) — *kamu boleh apa?* Memeriksa hak. Menghasilkan `403` kalau gagal.

Di sistem ini: `AccessTokenAuthenticator` mengurus yang pertama, `ExpenseAccessService` mengurus yang kedua.

### JWT — JSON Web Token

Token berisi data yang **ditandatangani secara kriptografis**. Bentuknya tiga bagian dipisah titik:

```
eyJhbGciOiJIUzI1NiJ9 . eyJzdWIiOiI5ZjhlLi4uIn0 . dBjftJeZ4CVP...
└──── header ────┘   └──── payload ────┘   └── signature ──┘
```

- **Header** — algoritma yang dipakai. Di sini **HMAC-SHA256**.
- **Payload** — isinya, disebut **claims**. Di sistem ini: `sub` (id user) dan `exp` (kapan kedaluwarsa).
- **Signature** — hasil tanda tangan header+payload memakai **signing key** rahasia yang hanya dimiliki server.

**Poin pentingnya: JWT tidak dienkripsi.** Siapa pun bisa membaca isinya. Yang dijamin adalah **integritas** — kalau ada satu huruf diubah, signature tidak cocok dan server menolaknya. Karena itu JWT tidak boleh berisi rahasia.

Manfaatnya: server bisa memverifikasi token dengan kunci yang dimilikinya sendiri, **tanpa query database**. Ini yang disebut **stateless authentication** — server tidak perlu mengingat sesi siapa pun.

Sistem ini menolak berjalan di produksi kalau `JWT_SIGNING_KEY` masih nilai bawaan atau kurang dari 32 karakter.

### Access token dan refresh token

Dua token dengan tugas berbeda:

| | Access token | Refresh token |
|---|---|---|
| Bentuk | JWT | string acak (opaque) |
| Umur | **15 menit** | **30 hari** |
| Dipakai untuk | setiap request | hanya menukar access token baru |
| Disimpan server? | tidak | ya, **ter-hash** |

Kenapa dua, bukan satu?

- Kalau satu token berumur panjang, token yang bocor bisa dipakai berbulan-bulan.
- Kalau satu token berumur pendek, pengguna harus login ulang tiap 15 menit.

Solusinya: access token berumur pendek untuk pemakaian sehari-hari, refresh token berumur panjang yang jarang dikirim dan **bisa dicabut** karena tersimpan di database.

Refresh token disimpan **ter-hash**, bukan apa adanya — sama seperti password. Kalau database bocor, penyerang mendapat hash, bukan token yang bisa dipakai.

### Bearer token

Cara token dikirim di header:

```
Authorization: Bearer eyJhbGciOiJIUzI1NiJ9...
```

"Bearer" berarti *siapa pun yang membawanya*. Tidak ada pemeriksaan tambahan bahwa pembawa itu memang pemiliknya — itulah kenapa HTTPS wajib.

### Silent refresh — alur lengkapnya

Ini yang terjadi saat access token kedaluwarsa di tengah pemakaian:

```
1. APIClient kirim request + access token
2. Server balas 401
3. APIClient tangkap 401 (hanya untuk request yang authorized)
4. Cek: refresh token masih berlaku?
   ├── tidak → kirim notifikasi sessionExpired → alert → layar login
   └── ya  ↓
5. POST /auth/refresh dengan refresh token
6. Server keluarkan pasangan token baru
7. Simpan ke Keychain
8. Ulangi request asli dengan access token baru
9. Pengguna tidak melihat apa pun
```

Langkah 8 itu intinya: request diulang otomatis, bukan gagal.

### Rate limiting

`AuthRateLimiter` adalah `actor` dengan **sliding window** — mencatat waktu tiap percobaan dan menghitung berapa yang terjadi dalam 60 detik terakhir. Lewat 10, tolak dengan `429`.

Tujuannya mencegah **brute force**: penyerang mencoba ribuan password secara otomatis.

*Batas ini saat ini hanya berlaku di jalur autentikasi, per kunci, di dalam memori satu proses. Rate limiting global per IP belum dipasang.*

---

# BAGIAN 4 — Sisi server

### Vapor dan SwiftNIO

**Vapor** — web framework untuk Swift. Menyediakan router, middleware, dan integrasi database. Open source, dibuat komunitas (bukan Apple).

**SwiftNIO** — lapisan jaringan di bawah Vapor. Dibuat Apple. Bersifat **non-blocking** dan **event-driven**: satu thread bisa melayani banyak koneksi karena saat sebuah request menunggu database, thread itu mengerjakan request lain, bukan diam menunggu.

**Event loop** — loop yang mengeksekusi pekerjaan begitu ada yang siap dikerjakan. Konsekuensinya: **jangan pernah memblokir event loop**. Semua operasi database di sini `async`.

### Middleware

Lapisan yang dilewati **setiap request sebelum sampai ke controller**, dan setiap response sebelum keluar. Seperti pos pemeriksaan berlapis.

Urutan di sistem ini:

```
Request
   ↓
FileMiddleware            — apakah ini permintaan file statis?
   ↓
APIErrorMiddleware        — pasang penangkap error untuk seluruh sisa rantai
   ↓
AccessTokenAuthenticator  — verifikasi JWT, pasang user ke request   (hanya route terlindungi)
   ↓
User.guardMiddleware()    — pastikan user benar-benar terpasang      (hanya route terlindungi)
   ↓
Controller
```

Kenapa pola ini berharga: **pemeriksaan auth ditulis sekali**, bukan diulang di tiap controller. Sebuah route terlindungi hanya karena terdaftar di grup yang benar — tidak ada yang bisa lupa menambahkan pemeriksaan.

`APIErrorMiddleware` memastikan semua error keluar dalam bentuk JSON yang seragam, dan **detail internal tidak bocor** ke klien. Pesan `500` selalu generik.

### Route dan router

**Router** mencocokkan method+path dengan fungsi penangan.

Struktur di sistem ini:

```
/health                     ← publik, untuk cek kesehatan
/swagger.json               ← dokumen OpenAPI
/api/v1/auth/...            ← publik (login, register, refresh)
/api/v1/guest-report/...    ← publik lewat token
/api/v1/expenses/...        ┐
/api/v1/groups/...          │
/api/v1/friendships/...     ├── TERLINDUNGI — wajib JWT valid
/api/v1/settlements/...     │
/api/v1/me                  ┘
```

**Health endpoint** dipakai Railway untuk mengecek container masih hidup.

### Controller

Menerjemahkan HTTP ke panggilan fungsi. Sengaja dibuat **tipis**: baca request, panggil service, kembalikan DTO.

Alasan: logika bisnis di dalam controller sulit diuji, karena butuh request HTTP palsu hanya untuk menguji hitungan.

### Service layer

Tempat logika bisnis sesungguhnya. Tidak tahu apa-apa soal HTTP. Bisa dipanggil dari controller, dari job terjadwal, atau dari test — sama saja.

Contoh: `ExpenseFinalizationService` dipanggil oleh controller (saat pengguna menekan finalisasi) **dan** oleh job terjadwal (saat batas waktu lewat). Satu logika, dua pemicu.

### DTO — Data Transfer Object

Objek yang khusus dibuat untuk melintasi batas jaringan, terpisah dari **model** database.

Kenapa tidak langsung mengirim model saja?

- Model berisi kolom yang tidak boleh dilihat klien (hash password).
- Mengganti nama kolom database tidak boleh merusak app yang sudah beredar.
- Satu respons sering menggabungkan beberapa tabel.

DTO adalah **kontrak**; model adalah **penyimpanan**. Memisahkan keduanya membuat skema bisa berubah tanpa mengubah API.

### OpenAPI / Swagger

Deskripsi API yang bisa dibaca mesin — daftar endpoint, bentuk input dan output. Di sini dihasilkan otomatis dari route yang sudah ada dan disajikan di `/swagger.json`.

Gunanya: kontrak API tervalidasi sebelum klien iOS mulai memakainya.

---

# BAGIAN 5 — Lapisan data

### Database dan PostgreSQL

**PostgreSQL** — sistem database relasional. **Relasional** artinya data tersimpan dalam tabel yang saling terhubung lewat kunci.

**Neon** — layanan PostgreSQL serverless yang dipakai di produksi. Tetap PostgreSQL biasa dari sudut pandang aplikasi.

### Istilah database

| Istilah | Arti |
|---|---|
| **Table** | satu jenis entitas — `expenses`, `users` |
| **Row** | satu entitas — satu bill |
| **Column** | satu atribut — `title`, `subtotal` |
| **Primary key** | pengenal unik satu baris. Di sini **UUID**, bukan angka berurut |
| **Foreign key** | kolom yang menunjuk baris di tabel lain |
| **Index** | struktur pencarian cepat untuk kolom tertentu |
| **Constraint** | aturan yang ditegakkan database sendiri |
| **NULL** | tidak ada nilai — berbeda dari nol atau string kosong |

**Kenapa UUID, bukan auto-increment:** id berurut membocorkan informasi (pesaing bisa menghitung berapa bill yang dibuat), dan bisa ditebak. UUID juga bisa dibuat klien sebelum menyentuh server — itulah yang dipakai saat menambah tamu.

### Foreign key dan ON DELETE

Foreign key menegakkan bahwa referensi selalu menunjuk sesuatu yang nyata. Yang penting adalah apa yang terjadi saat baris tujuan dihapus:

| Perilaku | Artinya |
|---|---|
| `ON DELETE CASCADE` | hapus juga baris yang menunjuknya |
| `ON DELETE SET NULL` | kosongkan referensinya, baris tetap hidup |
| `ON DELETE RESTRICT` | tolak penghapusan |

Sistem ini **mengubah** `expenses.group_id` dari `CASCADE` ke `SET NULL` lewat migrasi `MakeExpenseGroupOptional`. Efeknya nyata: dulu menghapus grup ikut menghapus seluruh riwayat bill di dalamnya. Sekarang bill tetap ada, hanya kehilangan kaitan grupnya.

### ORM dan Fluent

**ORM** (Object–Relational Mapping) — lapisan yang memetakan baris database ke objek dalam kode.

**Fluent** adalah ORM milik Vapor. Tanpa ORM:

```sql
SELECT * FROM expenses WHERE group_id = $1 AND status = 'final';
```

Dengan Fluent:

```swift
Expense.query(on: db)
    .filter(\.$group.$id == groupID)
    .filter(\.$status == "final")
    .all()
```

Keuntungan:

- **Type-safe** — salah nama kolom ketahuan saat kompilasi, bukan saat dijalankan.
- **Aman dari SQL injection** — nilai selalu dikirim sebagai parameter, tidak pernah disambung sebagai teks.
- **Relasi jadi properti** — `expense.$group` alih-alih menulis JOIN manual.

`@OptionalParent` adalah property wrapper Fluent yang membuat relasi boleh kosong — itulah yang membuat `expense.$group.id` bertipe `UUID?`.

Batasnya: hal yang spesifik PostgreSQL (constraint tertentu, index parsial) tidak bisa diungkapkan lewat Fluent. Karena itu sistem ini juga memakai **SQLKit** untuk menulis SQL mentah di migrasi tertentu.

### SQL injection

Serangan klasik: menyisipkan perintah SQL lewat input pengguna.

```
Nama diisi:  Budi'; DROP TABLE users; --
```

Kalau query disusun dengan menyambung teks, perintah itu ikut dijalankan. Dengan **parameterized query** — yang selalu dipakai ORM — nilai dikirim terpisah dari perintah, jadi isinya tidak pernah diperlakukan sebagai kode.

### Migration

Perubahan skema database yang **berversi dan berurutan**. Tiap migrasi punya `prepare()` (maju) dan `revert()` (mundur).

Sistem ini punya **20 migrasi** terdaftar. Fluent mencatat mana yang sudah dijalankan, jadi menjalankan ulang perintah migrasi hanya menerapkan yang baru.

**Migrasi di sini dijalankan manual.** Tidak ada `autoMigrate()`; `CMD` di Dockerfile hanya `serve`. Perubahan skema dilakukan sebagai langkah terpisah:

```bash
./SplitBillBackend migrate --yes --env production
```

Ini keputusan sadar: perubahan skema produksi tidak boleh terjadi sebagai efek samping dari deploy. Deploy yang gagal di tengah tidak boleh meninggalkan database setengah bermigrasi.

`MakeExpenseGroupOptional` mencari nama constraint lama secara dinamis lewat `information_schema`, bukan menuliskannya mati — karena nama yang dihasilkan otomatis bisa berbeda antar lingkungan. `revert()`-nya sengaja gagal kalau sudah ada baris `NULL`, karena membalikkan perubahan itu berarti menghancurkan data.

### Transaction dan ACID

**Transaction** — sekumpulan operasi yang berhasil semua atau gagal semua.

**ACID**:

| Huruf | Arti |
|---|---|
| **Atomicity** | semua atau tidak sama sekali |
| **Consistency** | constraint selalu terjaga |
| **Isolation** | transaksi bersamaan tidak saling mengacaukan |
| **Durability** | setelah commit, data bertahan meski server mati |

Relevan di sini: membuat bill menyentuh beberapa tabel sekaligus (`expenses`, `expense_items`, `expense_participants`). Tanpa transaksi, kegagalan di tengah meninggalkan bill tanpa item.

### Race condition dan advisory lock

**Race condition** — dua operasi bersamaan menghasilkan keadaan yang salah, tergantung siapa yang kebetulan lebih dulu.

Kasus nyata di app ini: dua orang menekan "settle" pada bill yang sama di detik yang sama. Tanpa perlindungan, keduanya membaca "belum diselesaikan", keduanya menulis penyelesaian, dan bill tercatat lunas dua kali.

**Advisory lock** adalah kunci yang disediakan PostgreSQL tapi **maknanya ditentukan aplikasi** — database tidak tahu apa yang dilindungi, ia hanya menjamin dua transaksi tidak memegang kunci bernomor sama secara bersamaan.

```sql
SELECT pg_advisory_xact_lock($1);
```

Akhiran `xact` berarti kunci otomatis terlepas saat transaksi selesai — tidak ada risiko kunci tertinggal karena lupa dilepas.

Konsekuensi penting: karena database tidak menegakkan makna kunci ini, **setiap jalur kode harus mengambil kunci yang sama**. Karena itu kunci dipasang di lapisan service, tempat semua jalur bertemu — bukan di controller.

Dipakai di dua tempat: finalisasi bill dan pencatatan penyelesaian.

---

# BAGIAN 6 — Uang

### Kenapa tidak boleh floating point

Bilangan pecahan biner tidak bisa mewakili sebagian pecahan desimal dengan tepat:

```
0.1 + 0.2 = 0.30000000000000004
```

Untuk grafik, itu tidak masalah. Untuk uang, itu selisih yang menumpuk dan tidak pernah cocok saat direkonsiliasi.

### Pendekatan sistem ini

**Semua jumlah adalah `Int64` dalam rupiah penuh.** Tidak ada `Float`, `Double`, atau `Decimal` di jalur finansial mana pun. `Rp 150.000` adalah `150000`.

Ini cocok dengan kenyataan: rupiah praktis tidak dipakai dalam pecahan sen. Untuk mata uang bersen, pola yang sama dipakai dengan menyimpan satuan terkecil (sen).

**Persentase disimpan sebagai basis point.** `fullRate = 10_000`, jadi 11% adalah `1100`. Sekali lagi: bilangan bulat, bukan `0.11`.

### Pembagian tanpa kehilangan rupiah

Membagi `Rp 100.000` untuk 3 orang menghasilkan `33.333,33…` — yang tidak bisa diwakili bilangan bulat.

`MoneyAllocator` membagi rata lalu membagikan sisanya secara **deterministik berdasarkan posisi**. Hasilnya: jumlah bagian selalu tepat sama dengan total, dan menjalankan perhitungan yang sama dua kali selalu memberi hasil identik.

**Determinisme** penting karena pengguna melihat angka ini. Kalau perhitungan diulang dan hasilnya bergeser satu rupiah, tidak ada yang percaya lagi.

### Penyederhanaan utang

Setelah semua klaim, muncul jaring utang: A berutang ke B, B berutang ke C, dan seterusnya.

`DebtSimplifier` menyederhanakannya menjadi transfer sesedikit mungkin. Ia **menolak bekerja kalau total saldo bukan nol** — kalau uang yang masuk dan keluar tidak seimbang, itu bug di hulu, dan lebih baik gagal keras daripada mengeluarkan angka yang salah.

---

# BAGIAN 7 — Job dan antrean

### Redis

Penyimpanan key-value di memori. Cepat, tapi bukan untuk data permanen. Di sini dipakai **hanya sebagai antrean job** — bukan sebagai cache, bukan sebagai database.

### Job queue

Pekerjaan yang tidak perlu selesai dalam siklus request-response. Pengguna tidak perlu menunggu.

`FinalizeTimedOutExpensesJob` berjalan **tiap menit**, menutup bill yang sudah lewat batas waktu klaim. Tanpa ini, satu orang yang tidak pernah merespons bisa menggantungkan bill selamanya.

Job memanggil `ExpenseFinalizationService` yang sama persis dengan yang dipanggil controller. Satu logika, dua pemicu — dan karena service itu memakai advisory lock, job dan pengguna yang menekan tombol di saat bersamaan tetap aman.

---

# BAGIAN 8 — CI/CD dan deploy

### CI — Continuous Integration

Tiap push memicu build dan test otomatis. Tujuannya: kode rusak ketahuan dalam hitungan menit, bukan saat sudah sampai pengguna.

**Pipeline backend** (`.github/workflows/backend.yml`):

```
1. Checkout kode
2. swift package resolve --force-resolved-versions
   └── pakai versi dependensi yang persis terkunci
3. swift build          ← warning dianggap error
4. swift test           ← unit + integrasi
   └── dengan PostgreSQL 18 dan Redis 8 sebagai service container
```

**Service container** — database sungguhan yang dijalankan khusus untuk CI, hidup selama pipeline berjalan lalu dibuang.

Kenapa tidak pakai mock: mock selalu setuju dengan asumsi penulisnya. Database sungguhan menolak foreign key yang salah, menegakkan constraint, dan berperilaku persis seperti produksi.

**Pipeline iOS** (`.github/workflows/ios.yml`): build dan jalankan test di simulator, lalu unggah hasilnya sebagai artifact.

### Warnings as errors

`-warnings-as-errors` di `Package.swift`, `SWIFT_TREAT_WARNINGS_AS_ERRORS: YES` di `project.yml`.

Alasannya sederhana: warning yang boleh diabaikan pasti akan diabaikan. Menumpuk 200 warning berarti yang ke-201 — yang sebenarnya penting — tidak akan terlihat.

### Docker

**Container** — aplikasi beserta seluruh isi sistem yang dibutuhkannya, dikemas jadi satu. Berjalan sama di laptop dan di server. Menghapus kelas masalah "di komputer saya jalan".

**Image** — cetakan yang bisa dijalankan. **Container** — instance yang sedang berjalan dari image itu.

**Multi-stage build** yang dipakai di sini:

```
Tahap 1 (builder)  — image besar berisi compiler Swift
                     kompilasi mode release
Tahap 2 (runtime)  — image ramping
                     salin binary hasil tahap 1
                     compiler tidak ikut
```

Hasilnya image produksi jauh lebih kecil, dan **permukaan serangannya lebih sempit** — tidak ada compiler atau perkakas build di dalam container yang menghadap internet.

`docker-compose.yml` menjalankan PostgreSQL dan Redis untuk pengembangan lokal.

### CD — Continuous Deployment

Railway membangun dari `Dockerfile` dan menjalankan container. Konfigurasi lewat **environment variable** — `DATABASE_URL`, `JWT_SIGNING_KEY`, `REDIS_URL`.

**Kenapa environment variable, bukan file konfigurasi:** rahasia tidak pernah masuk ke git, dan lingkungan yang berbeda memakai image yang sama persis tanpa perlu dibangun ulang.

Migrasi **tidak** ikut berjalan saat deploy. Dijalankan manual, sengaja.

### TestFlight

Distribusi beta Apple. Build iOS diunggah ke App Store Connect, penguji memasangnya lewat tautan undangan.

---

# BAGIAN 9 — Satu request, dilacak penuh

**Skenario: pengguna membuka detail sebuah bill.**

```
 1. Ketukan jari
       → SwiftUI View memicu aksi

 2. ExpenseDetailViewModel.load()

 3. ExpenseClient.detail(id:)
       → protokol; di test ini mock

 4. APIClient.perform(.get, path: "expenses/{id}")
       → actor: satu tugas pada satu waktu

 5. Ambil access token dari Keychain

 6. Susun request HTTP
       GET /api/v1/expenses/{id}
       Authorization: Bearer eyJ...
       ────────── HTTPS / TLS ──────────

 7. Railway meneruskan ke container

 8. SwiftNIO menerima di event loop

 9. FileMiddleware        → bukan file statis, teruskan
10. APIErrorMiddleware    → pasang penangkap error
11. AccessTokenAuthenticator
       → verifikasi signature JWT dengan signing key
       → baca claim `sub` (id user)
       → ambil User dari database
       → pasang ke request
       → gagal di sini = 401

12. guardMiddleware       → pastikan user terpasang

13. Router → ExpenseController.detail

14. ExpenseReadService.detail(...)

15. ExpenseAccessService.assertCanRead(...)
       ├── bill punya grup?  → cek keanggotaan grup (status accepted)
       └── tidak punya grup? → cek keikutsertaan di bill
       → gagal di sini = 403

16. Fluent menyusun query
       → SQL terparameterisasi
       → PostgreSQL (Neon)
       → baris kembali, dipetakan ke model

17. Model → DTO
       (hanya field yang boleh dilihat klien)

18. Encode JSON, status 200
       ────────── HTTPS / TLS ──────────

19. APIClient decode ke ExpenseDetail
       → kalau 401: silent refresh, ulangi dari langkah 6

20. ViewModel perbarui state

21. @Observable memicu gambar ulang

22. Layar terisi
```

**Dua tempat request ini bisa ditolak, dengan alasan berbeda:**

- Langkah 11 — **autentikasi** gagal. Kamu belum membuktikan siapa dirimu. `401`.
- Langkah 15 — **otorisasi** gagal. Sudah jelas siapa kamu, tapi bill ini bukan urusanmu. `403`.

---

# Rangkuman istilah

| Istilah | Satu kalimat |
|---|---|
| **ACID** | jaminan transaksi: atomik, konsisten, terisolasi, tahan lama |
| **Actor** | tipe Swift yang menjamin akses state satu per satu |
| **Advisory lock** | kunci PostgreSQL yang maknanya ditentukan aplikasi |
| **API** | kontrak tentang apa yang bisa diminta dan apa jawabannya |
| **Authentication** | membuktikan siapa kamu → `401` |
| **Authorization** | memeriksa kamu boleh apa → `403` |
| **Basis point** | 1/100 persen; `10_000` = 100% |
| **Bearer token** | token yang berlaku bagi siapa pun yang membawanya |
| **CI/CD** | build + test otomatis, lalu deploy otomatis |
| **Claims** | isi payload JWT |
| **Container** | aplikasi + lingkungannya, dikemas jadi satu |
| **Data race** | dua bagian kode menyentuh data sama bersamaan |
| **Dependency injection** | memberikan dependensi dari luar, bukan membuatnya sendiri |
| **DTO** | objek khusus untuk melintasi batas jaringan |
| **Event loop** | loop yang menjalankan pekerjaan begitu siap |
| **Foreign key** | kolom yang menunjuk baris di tabel lain |
| **HMAC-SHA256** | algoritma tanda tangan JWT di sistem ini |
| **Idempotent** | menjalankan dua kali sama hasilnya dengan sekali |
| **Index** | struktur pencarian cepat |
| **JWT** | token bertanda tangan; terbaca siapa saja, tak bisa dipalsukan |
| **Middleware** | lapisan yang dilewati setiap request |
| **Migration** | perubahan skema database yang berversi |
| **Mock** | implementasi palsu untuk keperluan test |
| **Non-blocking** | tidak diam menunggu; kerjakan hal lain |
| **ORM** | pemetaan baris database ke objek kode |
| **Primary key** | pengenal unik satu baris |
| **Protokol** | daftar kemampuan tanpa implementasi |
| **Race condition** | hasil salah yang bergantung urutan kebetulan |
| **Rate limiting** | membatasi jumlah percobaan per satuan waktu |
| **Refresh token** | token panjang umur untuk menukar access token |
| **REST** | URL sebagai sumber daya, method HTTP sebagai aksi |
| **Service container** | database sungguhan yang dijalankan khusus untuk CI |
| **SQL injection** | menyisipkan perintah SQL lewat input |
| **Stateless** | server tidak menyimpan sesi antar request |
| **TLS** | enkripsi yang membuat HTTP jadi HTTPS |
| **Transaction** | sekumpulan operasi: berhasil semua atau gagal semua |
| **UUID** | pengenal 128-bit yang praktis tidak mungkin bentrok |
