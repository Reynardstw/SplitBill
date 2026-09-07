-- seed.sql — reset SEMUA data transaksional lalu isi data dummy.
-- Jalankan SEKALI lewat psql, misal:
--   docker compose exec -T db psql -U vapor_username -d vapor_database -f - < seed.sql
--
-- Semua akun dummy pakai password: password123
-- Tabel migration history Fluent (_fluent_migrations) TIDAK disentuh.

BEGIN;

-- pgcrypto dipakai untuk gen_random_uuid() dan crypt() (bcrypt) supaya
-- password_hash yang di-generate di sini bisa dipakai login beneran lewat
-- endpoint /auth/login (Vapor pakai Bcrypt.verify yang kompatibel dengan
-- hash bcrypt standar dari crypt()/gen_salt('bf')).
CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ============================================================
-- 1) WIPE — urutan anak dulu baru induk (hindari FK restrict)
-- ============================================================
DELETE FROM expense_discount_allocations;
DELETE FROM item_claims;
DELETE FROM settlement_adjustments;
DELETE FROM settlements;
DELETE FROM expense_edit_log;
DELETE FROM expense_items;
DELETE FROM expense_participants;
DELETE FROM expenses;
DELETE FROM guest_report_tokens;
DELETE FROM group_members;
DELETE FROM groups;
DELETE FROM participants;
DELETE FROM friendships;
DELETE FROM refresh_tokens;
DELETE FROM users;

-- ============================================================
-- 2) USERS + PARTICIPANTS (1 participant per user, self-created)
-- ============================================================
WITH new_users(id, email, display_name) AS (
    VALUES
        (gen_random_uuid(), 'admin@splitbill.test', 'Kendse'),
        (gen_random_uuid(), 'rina@splitbill.test',  'Rina'),
        (gen_random_uuid(), 'budi@splitbill.test',  'Budi'),
        (gen_random_uuid(), 'citra@splitbill.test', 'Citra'),
        (gen_random_uuid(), 'dimas@splitbill.test', 'Dimas')
)
INSERT INTO users (id, email, display_name, password_hash, created_at, updated_at)
SELECT id, email, display_name, crypt('password123', gen_salt('bf')), now(), now()
FROM new_users;

INSERT INTO participants (id, user_id, guest_name, created_by, created_at)
SELECT gen_random_uuid(), id, NULL, id, now()
FROM users;

-- ============================================================
-- 3) FRIENDSHIPS
--    admin<->rina, admin<->budi, admin<->citra, rina<->budi : accepted
--    dimas -> admin : pending (buat test "Permintaan masuk")
-- ============================================================
INSERT INTO friendships (id, requester_id, addressee_id, pair_key, status, created_at, updated_at)
SELECT
    gen_random_uuid(),
    a.id, b.id,
    CASE WHEN a.id < b.id THEN a.id::text || ':' || b.id::text ELSE b.id::text || ':' || a.id::text END,
    status,
    now(), now()
FROM (
    VALUES
        ('admin@splitbill.test', 'rina@splitbill.test',  'accepted'),
        ('admin@splitbill.test', 'budi@splitbill.test',  'accepted'),
        ('admin@splitbill.test', 'citra@splitbill.test', 'accepted'),
        ('rina@splitbill.test',  'budi@splitbill.test',  'accepted'),
        ('dimas@splitbill.test', 'admin@splitbill.test', 'pending')
) AS pairs(requester_email, addressee_email, status)
JOIN users a ON a.email = pairs.requester_email
JOIN users b ON b.email = pairs.addressee_email;

-- ============================================================
-- 4) GROUPS + GROUP MEMBERS
--    Trip Bali        : admin(admin) + rina + budi + guest "Made (lokal)"
--    Kos Anggrek      : admin(admin) + citra
--    Kantor Lantai 5  : admin(admin) + guest "Pak Joko (OB)" + guest "Bu Sri (Katering)"
-- ============================================================
INSERT INTO groups (id, name, created_by, created_at, updated_at)
SELECT gen_random_uuid(), name, (SELECT id FROM users WHERE email = 'admin@splitbill.test'), now(), now()
FROM (VALUES ('Trip Bali'), ('Kos Anggrek'), ('Kantor Lantai 5')) AS g(name);

-- Guest participants dipakai di grup2 tsb (guest bukan user, jadi participant berdiri sendiri)
INSERT INTO participants (id, user_id, guest_name, created_by, created_at)
VALUES
    (gen_random_uuid(), NULL, 'Made (lokal)',    (SELECT id FROM users WHERE email = 'admin@splitbill.test'), now()),
    (gen_random_uuid(), NULL, 'Pak Joko (OB)',   (SELECT id FROM users WHERE email = 'admin@splitbill.test'), now()),
    (gen_random_uuid(), NULL, 'Bu Sri (Katering)', (SELECT id FROM users WHERE email = 'admin@splitbill.test'), now());

-- Trip Bali members
INSERT INTO group_members (id, group_id, participant_id, role, created_at)
SELECT gen_random_uuid(), (SELECT id FROM groups WHERE name = 'Trip Bali'), p.id, role, now()
FROM (
    VALUES
        ('admin@splitbill.test', 'admin'),
        ('rina@splitbill.test',  'member'),
        ('budi@splitbill.test',  'member')
) AS m(email, role)
JOIN participants p ON p.user_id = (SELECT id FROM users WHERE email = m.email);

INSERT INTO group_members (id, group_id, participant_id, role, created_at)
SELECT gen_random_uuid(), (SELECT id FROM groups WHERE name = 'Trip Bali'), p.id, 'member', now()
FROM participants p WHERE p.guest_name = 'Made (lokal)';

-- Kos Anggrek members
INSERT INTO group_members (id, group_id, participant_id, role, created_at)
SELECT gen_random_uuid(), (SELECT id FROM groups WHERE name = 'Kos Anggrek'), p.id, role, now()
FROM (
    VALUES
        ('admin@splitbill.test', 'admin'),
        ('citra@splitbill.test', 'member')
) AS m(email, role)
JOIN participants p ON p.user_id = (SELECT id FROM users WHERE email = m.email);

-- Kantor Lantai 5 members
INSERT INTO group_members (id, group_id, participant_id, role, created_at)
SELECT gen_random_uuid(), (SELECT id FROM groups WHERE name = 'Kantor Lantai 5'), p.id, 'admin', now()
FROM participants p WHERE p.user_id = (SELECT id FROM users WHERE email = 'admin@splitbill.test');

INSERT INTO group_members (id, group_id, participant_id, role, created_at)
SELECT gen_random_uuid(), (SELECT id FROM groups WHERE name = 'Kantor Lantai 5'), p.id, 'member', now()
FROM participants p WHERE p.guest_name IN ('Pak Joko (OB)', 'Bu Sri (Katering)');

-- ============================================================
-- 5) EXPENSES sederhana (tanpa discount/tax/service, biar bebas
--    dari perhitungan bertingkat) — status langsung 'final' dan
--    semua participant sudah 'has_acted' supaya kelihatan beres
--    di UI tanpa perlu klaim manual.
-- ============================================================

-- 5a. Trip Bali: "Sewa mobil + bensin" — total 1.150.000, split 3 orang (admin,rina,budi)
WITH e AS (
    INSERT INTO expenses (
        id, group_id, paid_by_participant_id, created_by, title, status, edit_locked,
        declared_total,
        discount_mode, discount_input_kind, discount_input_value, discount_amount,
        tax_input_kind, tax_input_value, tax_amount, tax_included,
        service_input_kind, service_input_value, service_amount, service_included,
        occurred_at, claim_timeout_at, finalized_at, financial_version, idempotency_key,
        created_at, updated_at
    )
    SELECT
        gen_random_uuid(),
        g.id,
        p_admin.id,
        u_admin.id,
        'Sewa mobil + bensin',
        'final',
        true,
        1150000,
        'equal', 'nominal', 0, 0,
        'nominal', 0, 0, false,
        'nominal', 0, 0, false,
        now(), now() + interval '7 days', now(), 1, NULL,
        now(), now()
    FROM groups g
    JOIN users u_admin ON u_admin.email = 'admin@splitbill.test'
    JOIN participants p_admin ON p_admin.user_id = u_admin.id
    WHERE g.name = 'Trip Bali'
    RETURNING id, group_id
)
INSERT INTO expense_items (id, expense_id, name, quantity, total_price, position, created_at, updated_at)
SELECT gen_random_uuid(), e.id, item.name, 1, item.price, item.pos, now(), now()
FROM e, (VALUES ('Sewa mobil', 900000, 0), ('Bensin', 250000, 1)) AS item(name, price, pos);

INSERT INTO expense_participants (id, expense_id, participant_id, position, has_acted, acted_at, created_at)
SELECT gen_random_uuid(), ex.id, p.id, row_number() OVER (ORDER BY p.id) - 1, true, now(), now()
FROM expenses ex
JOIN groups g ON g.id = ex.group_id AND g.name = 'Trip Bali'
JOIN group_members gm ON gm.group_id = g.id
JOIN participants p ON p.id = gm.participant_id
WHERE ex.title = 'Sewa mobil + bensin'
  AND p.guest_name IS NULL; -- hanya admin, rina, budi (bukan guest Made)

-- 5b. Kos Anggrek: "Listrik & air bulan ini" — total 310.000, split admin+citra
WITH e AS (
    INSERT INTO expenses (
        id, group_id, paid_by_participant_id, created_by, title, status, edit_locked,
        declared_total,
        discount_mode, discount_input_kind, discount_input_value, discount_amount,
        tax_input_kind, tax_input_value, tax_amount, tax_included,
        service_input_kind, service_input_value, service_amount, service_included,
        occurred_at, claim_timeout_at, finalized_at, financial_version, idempotency_key,
        created_at, updated_at
    )
    SELECT
        gen_random_uuid(),
        g.id,
        p_admin.id,
        u_admin.id,
        'Listrik & air bulan ini',
        'final',
        true,
        310000,
        'equal', 'nominal', 0, 0,
        'nominal', 0, 0, false,
        'nominal', 0, 0, false,
        now(), now() + interval '7 days', now(), 1, NULL,
        now(), now()
    FROM groups g
    JOIN users u_admin ON u_admin.email = 'admin@splitbill.test'
    JOIN participants p_admin ON p_admin.user_id = u_admin.id
    WHERE g.name = 'Kos Anggrek'
    RETURNING id, group_id
)
INSERT INTO expense_items (id, expense_id, name, quantity, total_price, position, created_at, updated_at)
SELECT gen_random_uuid(), e.id, item.name, 1, item.price, item.pos, now(), now()
FROM e, (VALUES ('Listrik', 250000, 0), ('Air', 60000, 1)) AS item(name, price, pos);

INSERT INTO expense_participants (id, expense_id, participant_id, position, has_acted, acted_at, created_at)
SELECT gen_random_uuid(), ex.id, p.id, row_number() OVER (ORDER BY p.id) - 1, true, now(), now()
FROM expenses ex
JOIN groups g ON g.id = ex.group_id AND g.name = 'Kos Anggrek'
JOIN group_members gm ON gm.group_id = g.id
JOIN participants p ON p.id = gm.participant_id
WHERE ex.title = 'Listrik & air bulan ini';

COMMIT;

-- ============================================================
-- Ringkasan
-- ============================================================
\echo 'Seed selesai. Semua akun dummy pakai password: password123'
SELECT email, display_name FROM users ORDER BY email;
