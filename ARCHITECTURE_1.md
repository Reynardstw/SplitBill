# SplitYuk — Codebase Map

Penjelasan per folder dan per file. Monorepo: satu git repo berisi app iOS dan backend Vapor yang dibangun terpisah.

```
splitbill/
├── splitbill-ios/          # aplikasi iOS (SwiftUI)
├── splitbill-backend/      # REST API (Vapor 4)
├── docs/                   # spesifikasi produk & kontrak API
└── .github/workflows/      # CI
```

Prinsip yang berlaku di seluruh repo:

- **Semua perhitungan uang ada di backend.** Klien hanya menampilkan.
- **Uang disimpan sebagai `Int64` rupiah penuh.** Tidak ada floating point di jalur finansial mana pun. Persentase disimpan sebagai basis point (10.000 = 100%).
- **Warning dianggap error** di kedua sisi.

---

# FRONT END — `splitbill-ios/`

App SwiftUI, target iOS 26, Swift 6 dengan strict concurrency `complete`. Nol dependensi pihak ketiga.

## `App/` — titik masuk & state global

Yang hidup sepanjang umur aplikasi, bukan milik satu layar.

| File | Fungsi |
|---|---|
| `SplitBillApp.swift` | `@main`. Entry point, merakit dependensi, menyuntikkan `AppState` dan `AppRouter` ke environment. |
| `RootView.swift` | Memilih tampilan berdasarkan status login: layar autentikasi atau tab bar. Memasang alert "Session Expired". Berisi layar Profile. |
| `AppState.swift` | `@Observable`. Status login, identitas user, flag `didSessionExpire` yang dinyalakan saat refresh token gagal. |
| `AppRouter.swift` | Enum `AppTab` (home, groups, friends, activity, profile) dan `AppRoute` (friends, group, expense). Navigasi lintas-layar tanpa layar saling mengenal — Home bisa melempar ke detail bill tanpa mengimpor modul Expenses. |
| `AppEnvironment.swift` | Membaca `SPLITBILL_API_BASE_URL` dari Info.plist, jatuh ke URL produksi kalau tidak diset. Ini yang membuat build lokal bisa menunjuk ke server lain tanpa mengubah kode. |

## `Core/` — infrastruktur, bukan fitur

Tidak ada yang tahu soal bill, grup, atau teman. Bisa dipindah ke app lain apa adanya.

### `Core/Networking/`

| File | Fungsi |
|---|---|
| `APIClient.swift` | `actor` — satu-satunya pintu keluar ke jaringan. Menyusun request, menyisipkan Bearer token, dan menangani 401 dengan **refresh diam-diam lalu mengulang request**. Kalau refresh gagal, kirim notifikasi `apiClientSessionExpired`. Dibuat `actor` supaya beberapa request bersamaan tidak memicu refresh berbarengan. |
| `APIError.swift` | Tipe error jaringan, memetakan kode status dan pesan error dari server. |
| `FeatureClients.swift` | Protokol per domain (`ExpenseClient`, `GroupClient`, `FriendshipClient`, `MeClient`) plus implementasinya di atas `APIClient`. Protokol ini yang membuat ViewModel bisa diuji — test menyuntik mock, bukan jaringan sungguhan. |

### `Core/Authentication/`

| File | Fungsi |
|---|---|
| `AuthCredentials.swift` | Access token, refresh token, dan waktu kedaluwarsa masing-masing. `Codable` supaya bisa masuk Keychain. |
| `KeychainTokenStore.swift` | Menyimpan kredensial di Keychain (`kSecClassGenericPassword`), bukan UserDefaults. Token tetap ada setelah app ditutup, dan tidak ikut terbaca backup biasa. |

### `Core/Formatting/`

| File | Fungsi |
|---|---|
| `IDRFormatter.swift` | Mengubah `Int64` rupiah jadi teks. Terpusat di satu tempat supaya format uang tidak berbeda antar layar. |

## `Domain/Models/` — bentuk data

| File | Fungsi |
|---|---|
| `APIModels.swift` | Semua tipe respons: `ExpenseDetail`, `GroupDetail`, `GroupParticipant`, `ResolvedParticipant`, ringkasan bill. Cerminan DTO backend. Perhatikan `groupID: UUID?` — optional, karena bill bisa berdiri tanpa grup. |
| `APIRequests.swift` | Semua tipe request yang dikirim ke server. |

## `Features/` — satu folder per area layar

Pola yang dipakai konsisten: `…Screen.swift` untuk tampilan, `…ViewModel.swift` untuk state dan logika. ViewModel tidak mengimpor SwiftUI; Screen tidak memanggil jaringan.

### `Features/Home/`

| File | Fungsi |
|---|---|
| `HomeScreen.swift` | Layar utama. Judul `Hi {nama}`, kartu ringkasan (You're owed / You owe), daftar bill terbaru, tombol `+`. |
| `HomeViewModel.swift` | State Home; memuat ringkasan dan daftar bill. |
| `NewBillFlowScreen.swift` | **Alur dua tahap dalam satu sheet.** Enum `Stage` (picking → group/standalone). Tahap 1 memilih peserta, tahap 2 mengisi bill. Berisi aturan "grup murni": kalau yang dipilih hanya satu grup utuh tanpa tambahan, bill memakai `group_id`; kalau ada campuran, bill berdiri sendiri tanpa grup. |
| `AdHocParticipantPickerSheet.swift` | Tahap 1 — pilih grup, teman, atau tambah tamu. Dipasang sebagai root sheet, bukan sheet bersarang. |
| `AdHocParticipantPickerViewModel.swift` | State pemilihan peserta, validasi minimal dua orang. |
| `GroupPickerViewModel.swift` | Daftar grup untuk dipilih. |

### `Features/Expenses/`

| File | Fungsi |
|---|---|
| `ManualExpenseScreen.swift` | Form pembuatan bill: judul, peserta, scan/upload struk, daftar item (dengan tombol hapus X), diskon dan biaya, ringkasan. Toolbar menampilkan **Back** kalau datang dari tahap sebelumnya, **Cancel** kalau berdiri sendiri — sesuai HIG soal modality. |
| `ManualExpenseViewModel.swift` | Semua logika pembuatan bill: `groupID: UUID?`, daftar peserta, tamu yang belum tersimpan (`pendingGuests`), validasi. Tamu baru dibuat di server saat bill disimpan, bukan saat diketik — jadi draf yang dibatalkan tidak meninggalkan sampah. |
| `ExpenseDetailScreen.swift` | Detail bill: ringkasan, peserta, item, penyelesaian. Menampilkan Accept/Reject ke semua peserta. |
| `ExpenseDetailViewModel.swift` | Memuat detail, klaim item, respons peserta, aksi penyelesaian. |

### `Features/ReceiptScan/` — OCR struk

Bagian paling padat logika di sisi iOS.

| File | Fungsi |
|---|---|
| `DocumentScannerView.swift` | Pembungkus `VNDocumentCameraViewController` (VisionKit) ke SwiftUI lewat `UIViewControllerRepresentable`. Juga mengecek izin kamera. |
| `ReceiptImporter.swift` | Menjalankan `RecognizeTextRequest` (Vision) pada gambar, mengubah hasilnya jadi daftar baris berisi teks, confidence, dan `boundingBox`. |
| `ReceiptModels.swift` | Tipe data hasil OCR dan hasil parsing. |
| `ColumnReceiptParser.swift` | **Inti parser.** Menemukan struktur dari koordinat, bukan dari kata kunci: potong wilayah ringkasan dulu, kelompokkan posisi-x semua angka untuk menemukan kolom harga (kluster terpadat, yang paling kanan menang saat seri), lalu pasangkan tiap harga dengan nama terdekat secara vertikal di sebelah kirinya. Catatan penting: sumbu Y Vision **naik dari bawah**, bukan turun dari atas seperti UIKit. |
| `ReceiptParser.swift` | Lapisan di atasnya: item diambil dari `ColumnReceiptParser`, nilai ringkasan (subtotal, pajak, layanan) dibaca lewat kata kunci dengan cadangan berbasis posisi. Tidak pernah menebak nama merchant. |

### `Features/Groups/`

| File | Fungsi |
|---|---|
| `GroupsScreen.swift` | Daftar grup, undangan masuk, pembuatan grup baru. |
| `GroupsViewModel.swift` | State daftar grup. |
| `GroupDetailScreen.swift` | Isi satu grup: bill, anggota, tambah teman, tambah tamu. |
| `GroupDetailViewModel.swift` | State detail grup. |

### `Features/Friends/`

| File | Fungsi |
|---|---|
| `FriendsScreen.swift` | Daftar teman, permintaan pertemanan masuk, kirim permintaan. |
| `FriendsViewModel.swift` | State pertemanan. |

### `Features/Activity/`

| File | Fungsi |
|---|---|
| `ActivityScreen.swift` | Riwayat bill yang melibatkan user. |

### `Features/Shared/` — komponen lintas layar

| File | Fungsi |
|---|---|
| `RecentBillsViewModel.swift` | Logika daftar bill terbaru, dipakai Home dan Activity. Warna avatar diturunkan dari `groupID ?? id`. |
| `ParticipantAvatarButton.swift` | Avatar bulat berisi inisial, menandai tamu dan status terpilih. |
| `AddParticipantTileButton.swift` | Tombol "+" berbentuk kotak untuk menambah peserta. |
| `LiquidGlassPlusButton.swift` | Tombol "+" bergaya liquid glass. |

> `AddParticipantTileButton` dan `LiquidGlassPlusButton` sisa dari iterasi UI sebelumnya dan saat ini tidak dipakai di layar mana pun. Kandidat dihapus.

### `Features/Authentication/`

| File | Fungsi |
|---|---|
| `AuthenticationScreen.swift` | Layar masuk dan daftar. |
| `AuthenticationViewModel.swift` | Validasi form, panggilan login/register, penyimpanan token. |

## `Tests/` dan `UITests/`

Swift Testing (`@Suite`, `@Test`, `#expect`) untuk unit test; XCTest untuk UI test.

| File | Menguji |
|---|---|
| `ReceiptParserTests.swift` | Parser kolom: hanya baris berharga yang jadi item, bill tidak pernah dinamai otomatis, struk tanpa kolom harga menghasilkan daftar kosong, hasil confidence rendah ditandai. |
| `ReceiptImportFlowTests.swift` | Alur dari OCR sampai form terisi. |
| `ManualExpenseViewModelTests.swift` | Aturan pembuatan bill, termasuk syarat bill tanpa grup. |
| `GroupsViewModelTests.swift`, `GroupDetailViewModelTests.swift` | State grup. |
| `AuthenticationViewModelTests.swift` | Validasi dan alur login. |
| `UITests/SplitBillUITests.swift` | Satu alur kritis: app terbuka dalam keadaan logout dan menampilkan tombol Log In / Sign Up. |

## Berkas konfigurasi

| File | Fungsi |
|---|---|
| `project.yml` | Definisi proyek untuk XcodeGen. Target, build setting, kunci Info.plist, bundle ID. Proyek didefinisikan sebagai YAML supaya perubahan target terlihat di diff dan tidak memicu konflik merge seperti `.xcodeproj` mentah. |

---

# BACK END — `splitbill-backend/`

Vapor 4 + Fluent + PostgreSQL. Redis dipakai untuk antrean job. Dideploy ke Railway lewat Docker.

## Titik masuk

| File | Fungsi |
|---|---|
| `entrypoint.swift` | `@main`. Menyalakan aplikasi Vapor. |
| `configure.swift` | Semua perakitan: koneksi database, Redis, middleware, pendaftaran migrasi, penjadwalan job. Satu tempat untuk melihat apa saja yang aktif. |
| `routes.swift` | Peta route. Mendaftarkan semua controller dan menyajikan dokumen OpenAPI. |
| `Package.swift` | Manifest SwiftPM. Dependensi dan flag compiler — termasuk `-warnings-as-errors`. |

## `Models/` — tabel database

Satu file per tabel, memakai property wrapper Fluent.

| File | Mewakili |
|---|---|
| `User.swift` | Akun: email, hash kata sandi. |
| `Participant.swift` | Orang di dalam sebuah bill. Bisa terhubung ke `User` (pemilik akun) atau berdiri sendiri (tamu). Pemisahan ini yang memungkinkan tamu ikut dibagi tanpa harus mendaftar. |
| `BillGroup.swift` | Grup persisten. |
| `GroupMember.swift` | Keanggotaan grup dengan status (pending/accepted). |
| `Friendship.swift` | Relasi pertemanan dua arah dengan status. |
| `Expense.swift` | Bill. `@OptionalParent` ke grup — sebuah bill **boleh** tidak punya grup. |
| `ExpenseItem.swift` | Satu baris item di dalam bill. |
| `ExpenseParticipant.swift` | Siapa saja yang terlibat di satu bill, termasuk status penolakan. |
| `ItemClaim.swift` | Klaim seseorang atas sebuah item. |
| `ExpenseDiscountAllocation.swift` | Pembagian diskon ke tiap peserta. |
| `ExpenseEditLog.swift` | Jejak perubahan bill yang sudah final, mencatat siapa pelakunya. |
| `Settlement.swift` | Catatan penyelesaian utang. |
| `SettlementAdjustment.swift` | Koreksi atas penyelesaian, dengan siklus hidupnya sendiri. |
| `RefreshToken.swift` | Refresh token tersimpan (ter-hash). |
| `GuestReportToken.swift` | Token sekali pakai supaya tamu bisa melihat tagihannya tanpa akun. |
| `ModelEnums.swift` | Enum bersama: status, jenis, peran. |

## `Migrations/` — perubahan skema

**Dijalankan manual, tidak ada `autoMigrate()`.** Dockerfile hanya menjalankan `serve`. Migrasi dijalankan sendiri lewat `migrate --yes`. Pilihan ini disengaja: perubahan skema di produksi tidak boleh terjadi sebagai efek samping dari deploy.

| Kelompok | File |
|---|---|
| Tabel awal | `CreateUsers`, `CreateParticipants`, `CreateGroups`, `CreateGroupMembers`, `CreateFriendships`, `CreateExpenses`, `CreateExpenseItems`, `CreateExpenseParticipants`, `CreateItemClaims`, `CreateSettlements`, `CreateRefreshTokens` |
| Penambahan berikutnya | `CreateExpenseDiscountAllocations`, `CreateExpenseEditLog`, `CreateSettlementAdjustments`, `CreateGuestReportTokens` |
| Perubahan kolom | `AddGroupMemberStatus`, `AddExpenseParticipantRejection`, `AddExpenseEditLogActorKind`, `AddSettlementAdjustmentLifecycle` |
| Perubahan struktural | `MakeExpenseGroupOptional` — membuat `group_id` nullable dan mengubah foreign key dari `ON DELETE CASCADE` ke `ON DELETE SET NULL`. Artinya menghapus grup tidak lagi ikut menghapus bill-nya. Nama constraint lama dicari dinamis lewat `information_schema`, bukan ditulis mati. |

## `Controllers/` — lapisan HTTP

Tipis. Tugasnya: baca request, panggil service, kembalikan DTO. Tidak ada logika bisnis di sini.

| File | Menangani |
|---|---|
| `AuthController.swift` | Register, login, refresh, logout. |
| `ExpenseController.swift` | Pembuatan bill (jalur grup dan jalur berdiri sendiri), detail, klaim item, finalisasi, `POST /participants/resolve`. |
| `GroupController.swift` | CRUD grup, undangan, keanggotaan. |
| `FriendshipController.swift` | Permintaan dan daftar pertemanan. |
| `SettlementController.swift` | Penyelesaian dan koreksinya. |
| `MeController.swift` | Ringkasan untuk user saat ini: total terutang, bill terbaru. |
| `GuestReportController.swift` | Akses tamu lewat token. |

## `DTOs/` — bentuk request dan respons

Terpisah dari model supaya bentuk API tidak terikat bentuk tabel. Mengubah kolom tidak otomatis mengubah kontrak API.

| File | Untuk |
|---|---|
| `AuthDTOs.swift` | Payload autentikasi. |
| `ExpenseDTOs.swift` | Bill, item, tamu baru, `ResolveParticipantsRequest`/`Response`. |
| `GroupDTOs.swift` | Grup dan keanggotaan. |
| `FriendshipDTOs.swift` | Pertemanan. |
| `SettlementDTOs.swift` | Penyelesaian. |
| `MeDTOs.swift` | Ringkasan beranda. `groupID` dan `groupName` keduanya optional. |
| `GuestReportDTOs.swift` | Laporan tamu. |
| `APIErrorResponse.swift` | Bentuk error yang seragam. |

## `Services/` — tempat logika bisnis berada

### `Services/Financial/` — matematika uang

Murni, tanpa menyentuh database, jadi bisa diuji tanpa Postgres.

| File | Fungsi |
|---|---|
| `MoneyAllocator.swift` | Membagi sejumlah uang ke beberapa penerima tanpa kehilangan satu rupiah pun. Sisa pembagian dibagikan secara deterministik berdasarkan posisi — dua kali menjalankan hal yang sama selalu memberi hasil identik. |
| `RateResolver.swift` | Pajak dan biaya layanan dalam basis point (`fullRate = 10_000`). Memisahkan nilai yang sudah termasuk dan yang belum. |
| `ExpenseCalculator.swift` | Perhitungan utama: dari item, klaim, diskon, pajak, dan biaya, menjadi jumlah yang ditanggung tiap orang. |
| `DebtSimplifier.swift` | Menyederhanakan jaring utang jadi sesedikit mungkin transfer. Menolak bekerja kalau total saldo tidak nol — kalau uang tidak seimbang, itu bug, bukan hal yang boleh dibulatkan. |
| `FinancialTypes.swift` | Tipe bersama: saldo, utang tersederhana. |
| `FinancialError.swift` | Error yang mungkin muncul di jalur finansial. |

### `Services/Expenses/`

| File | Fungsi |
|---|---|
| `ExpenseCreationService.swift` | Membuat bill. Dua cabang: lewat grup, atau berdiri sendiri (butuh minimal dua peserta, membuat tamu, memvalidasi peserta yang sudah ada). |
| `ExpenseAccessService.swift` | **Satu-satunya sumber kebenaran untuk hak baca.** Kalau bill punya grup, cek keanggotaan grup; kalau tidak, cek keikutsertaan di bill itu sendiri. Dipusatkan supaya tidak ada dua tempat yang menjawab beda. |
| `ExpenseReadService.swift` | Mengambil detail bill setelah lolos pemeriksaan akses. |
| `ItemClaimService.swift` | Klaim dan pelepasan klaim item. |
| `ExpenseFinalizationService.swift` | Menutup bill. Mensyaratkan setiap pemilik akun sudah memberi respons. Dikunci dengan advisory lock. |
| `FinalExpenseEditService.swift` | Menyunting bill yang sudah final, dengan jejak audit. |
| `ResolvedExpenseAmounts.swift` | Menormalkan subtotal, diskon, pajak, dan layanan jadi satu nilai yang bisa dipakai bersama. |
| `StandaloneParticipantService.swift` | Untuk bill tanpa grup: mencocokkan email teman, membuat tamu, memastikan peserta berakun memang teman yang sudah diterima dan tamu memang dibuat oleh pembuat bill. |

### Service lain

| File | Fungsi |
|---|---|
| `Services/Authentication/AuthService.swift` | Register, login, rotasi refresh token. |
| `Services/Authentication/AccessTokenPayload.swift` | Isi klaim JWT. |
| `Services/Authentication/AuthConfiguration.swift` | Secret dan masa berlaku token. |
| `Services/Authentication/TokenHasher.swift` | Meng-hash refresh token sebelum disimpan — bocornya database tidak berarti bocornya sesi. |
| `Services/Authentication/AuthRateLimiter.swift` | `actor` dengan jendela geser, membatasi percobaan login (default 10 per 60 detik) per kunci. |
| `Services/Groups/GroupService.swift` | Pembuatan grup, undangan, keanggotaan. |
| `Services/Friendships/FriendshipService.swift` | Siklus hidup pertemanan. |
| `Services/Settlements/SettlementService.swift` | Mencatat penyelesaian, dikunci advisory lock. |
| `Services/Settlements/SettlementAdjustmentService.swift` | Koreksi penyelesaian. |
| `Services/Me/MeService.swift` | Ringkasan beranda. Query gabungan: bill dari grup yang diikuti **atau** bill yang diikuti langsung. |
| `Services/Guests/GuestReportService.swift` | Membuat dan mencabut token laporan tamu. Otorisasi memakai pembuat bill, bukan pembuat grup — karena bill bisa tidak punya grup. |

## `Middleware/`

| File | Fungsi |
|---|---|
| `AccessTokenAuthenticator.swift` | Memvalidasi Bearer JWT dan memasang user ke request. |
| `APIErrorMiddleware.swift` | Menerjemahkan error apa pun menjadi respons JSON yang seragam. Detail internal tidak bocor ke klien. |

## `Jobs/`

| File | Fungsi |
|---|---|
| `FinalizeTimedOutExpensesJob.swift` | Job terjadwal. Menutup bill yang sudah lewat batas waktu klaim, supaya bill tidak menggantung selamanya karena satu orang tidak merespons. |

## `Tests/AppTests/`

| File | Menguji |
|---|---|
| `Financial/MoneyAllocatorTests.swift` | Pembagian tidak kehilangan atau menciptakan rupiah. |
| `Financial/RateResolverTests.swift` | Perhitungan basis point. |
| `Financial/ExpenseCalculatorTests.swift` | Perhitungan bill menyeluruh. |
| `Financial/ExpenseAmountResolverTests.swift` | Normalisasi nilai. |
| `Financial/DebtSimplifierTests.swift` | Penyederhanaan utang, termasuk penolakan saat tidak seimbang. |
| `Financial/FinancialTestFixtures.swift` | Data uji bersama. |
| `AuthenticationTests.swift` | Register, login, refresh. |
| `HealthRouteTests.swift` | Endpoint kesehatan. |
| `Integration/ExpenseFlowIntegrationTests.swift` | Alur menyeluruh terhadap **Postgres sungguhan**, bukan mock. Termasuk alur bill tanpa grup. Semua test integrasi tinggal di satu suite ini — Swift Testing menjalankan suite secara paralel, jadi suite kedua akan berebut database yang sama. |

## Berkas operasional

| File | Fungsi |
|---|---|
| `Dockerfile` | Build dua tahap: kompilasi rilis, lalu salin binary ke image runtime ramping. `CMD`-nya hanya `serve`. |
| `docker-compose.yml` | Postgres dan Redis untuk pengembangan lokal. |
| `README.md` | Perintah setup dan menjalankan. |

---

# DOKUMEN & CI

| Path | Isi |
|---|---|
| `README.md` | Gambaran umum repo. |
| `AGENTS.md` | Konvensi repo. |
| `docs/product-spec.md` | Spesifikasi MVP. Menegaskan app ini melacak, bukan memproses pembayaran. |
| `docs/api-contract.md` | Kontrak API. |
| `docs/xcode-cloud.md` | Setup Xcode Cloud. |
| `.github/workflows/backend.yml` | CI backend. Menjalankan test dengan Postgres sebagai service container. |
| `.github/workflows/ios.yml` | CI iOS. Build dan test di simulator. |

---

# Dua alur yang paling menjelaskan sistem ini

**Membuat bill dari struk**

```
DocumentScannerView   (VisionKit — ambil gambar)
  → ReceiptImporter   (Vision — teks + koordinat)
  → ColumnReceiptParser (temukan kolom harga, pasangkan nama)
  → ManualExpenseViewModel (jadi item yang bisa disunting)
  → POST /expenses
  → ExpenseController
  → ExpenseCreationService (+ StandaloneParticipantService kalau tanpa grup)
  → tersimpan
```

**Menyelesaikan bill**

```
setiap peserta accept/reject item
  → ExpenseFinalizationService  (advisory lock; butuh semua pemilik akun sudah merespons)
  → ExpenseCalculator           (siapa menanggung berapa)
  → DebtSimplifier              (jaring utang → transfer seminimal mungkin)
  → SettlementService           (catat pembayaran, advisory lock)
```

Dua advisory lock itu ada karena dua orang bisa menekan tombol yang sama pada detik yang sama.
