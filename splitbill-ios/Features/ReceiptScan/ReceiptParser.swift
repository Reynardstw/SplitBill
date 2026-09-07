import Foundation

struct ReceiptParser: Sendable {
    private static let maxPlausibleItemPrice: Int64 = 50_000_000

    private enum SummaryKind {
        case subtotal, discount, tax, service, total
        /// Label yang SELALU diikuti 1 angka di struk (nominal tunai,
        /// kembalian) tapi angkanya bukan bagian dari total belanja. Tetap
        /// perlu "makan" 1 slot angka — supaya urutan pasangan label→angka
        /// lain gak geser saat OCR misahin semua label dari semua angka —
        /// lalu hasilnya dibuang.
        case ignoredWithAmount
    }

    private static let summaryKeywords: [(kind: SummaryKind, words: [String])] = [
        (.discount, ["discount", "diskon", "promo", "potongan"]),
        (.service, ["service", "layanan", "svc"]),
        (.tax, ["tax", "pajak", "pb1", "ppn", "vat"]),
        (.subtotal, ["subtotal", "sub total"]),
        (.total, ["grand total", "total bayar", "amount due", "total"]),
        (.ignoredWithAmount, ["tunai", "cash", "kembali", "change", "bayar"])
    ]

    /// Baris yang harus dibuang total (bukan item, bukan ringkasan finansial,
    /// gak perlu "makan" slot angka apapun) — metadata toko/struk.
    private static let ignoredWords = [
        "alamat", "address", "telp", "phone", "table", "meja", "cashier", "kasir",
        "transaction", "transaksi", "receipt", "invoice", "payment", "pembayaran",
        "debit", "credit", "qris", "thank", "terima kasih",
        "gst", "npwp", "kode struk", "kode transaksi", "no. struk", "nomor struk",
        "tanggal", "date", "time", "waktu", "jam",
        "wifi", "wi-fi", "password", "pass wifi", "kata sandi",
        "mode", "metode", "no.", "nomor", "note", "catatan", "keterangan",
        "save paper", "hemat kertas", "www.", "http", ".com",
        "pelanggan", "customer", "facebook", "twitter", "instagram", "tiktok",
        "powered by", "follow", "ig:", "@"
    ]

    /// Penanda "sekarang masuk ke bagian info transaksi", dipakai buat nentuin
    /// akhir zona header toko. Baris SEBELUM penanda pertama yang ketemu ini
    /// dianggap header (nama toko/alamat/no. telp) dan gak pernah dicoba jadi
    /// item, walau baris itu diakhiri angka (kayak "Jl. Prof. DR. Satrio Kav. 18").
    ///
    /// PENTING: kata-kata di sini HARUS spesifik ke konteks "field info
    /// transaksi berlabel" (kode struk, nomor invoice/order) — bukan kata
    /// umum kayak "meja"/"table"/"tanggal"/"kasir"/"date" yang JUSTRU sering
    /// muncul di BARIS PALING AWAL struk (mis. "TABLE: TR6" sebagai nomor
    /// meja yang dicetak duluan, sebelum apapun lainnya). Kalau kata umum
    /// begitu ikut masuk daftar ini dan kebetulan match di baris pertama,
    /// header zone jadi kosong total dan SEMUA baris (termasuk baris
    /// administratif lain) ikut kecampur ke proses parsing item — pernah
    /// kejadian persis ini dengan kata "table".
    private static let transactionStartMarkers = [
        "kode struk", "kode transaksi", "no. transaksi", "struk no",
        "rcot#", "invoice", "order"
    ]

    /// Ambang harga minimum buat "baris ini kemungkinan besar item makanan/
    /// barang beneran", bukan kode/nomor administratif yang kebetulan
    /// keangkut jadi kandidat (mis. "Rcot#:A18000" -> 18000). Dipakai sebagai
    /// sinyal TAMBAHAN buat nentuin header zone: begitu ketemu baris dengan
    /// harga di atas ambang ini, itu tanda kita udah masuk ke daftar barang.
    /// Angka ini sengaja rendah (bukan filter harga item final, cuma sinyal
    /// "udah lewat header") supaya gak nolak item murah yang sah.
    private static let minimumPlausibleItemPriceForHeaderDetection: Int64 = 5_000

    // MARK: - Entry point

    func parse(lines: [ReceiptTextLine]) -> ReceiptDraft {
        var reviewLines: [ReceiptTextLine] = []
        for line in lines where line.hasLowConfidence { reviewLines.append(line) }

        let transactionStartIndex = lines.firstIndex { line in
            let normalized = line.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return Self.transactionStartMarkers.contains(where: normalized.contains)
        } ?? 0

        var merchantName: String?
        for line in lines.prefix(transactionStartIndex) {
            let cleaned = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if merchantName == nil, looksLikeMerchant(cleaned) { merchantName = cleaned }
        }

        let body = groupIntoVisualRows(Array(lines[transactionStartIndex...]))
        #if DEBUG
        for (index, line) in body.enumerated() {
            print("[ReceiptGrouped] \(index): \(line.text) (confidence: \(line.confidence))")
        }
        #endif
        let result = parseBody(body)

        var subtotal = result.subtotal
        var total = result.total
        let itemSubtotal = result.items.reduce(Int64.zero) { $0 + $1.totalPrice }
        if subtotal == nil, itemSubtotal > 0 { subtotal = itemSubtotal }

        // Basis buat ngitung TOTAL kalau baris "Total"-nya sendiri gagal
        // ke-OCR utuh: pakai SUBTOTAL YANG TERCETAK DI STRUK (kalau ada)
        // sebagai sumber kebenaran, bukan hasil jumlah ulang harga item —
        // OCR angka per item bisa meleset 1-2 digit, sedangkan subtotal
        // yang tercetak itu sudah dihitung benar oleh mesin kasirnya sendiri.
        let totalBasis = result.subtotal ?? itemSubtotal
        if total == nil, totalBasis > 0 {
            total = max(0, totalBasis - result.discount + result.tax + result.service)
        }

        return .init(
            merchantName: merchantName,
            items: result.items,
            subtotal: subtotal,
            discount: result.discount,
            tax: result.tax,
            service: result.service,
            total: total,
            reviewLines: reviewLines
        )
    }

    // MARK: - Visual row grouping (posisi, bukan urutan/tebakan pola)

    /// Vision OCR kadang balikin SATU baris visual struk sebagai BEBERAPA
    /// observation terpisah — nama item di kolom kiri, quantity di tengah,
    /// harga di kanan (layout tabel bergaris); atau bahkan SATU KATA kepotong
    /// jadi 2 observation kalau foto struknya kurang tajam/miring (mis. "Nasi
    /// Ijo" -> "Nas i" + "Ijo"). Pendekatan lama (nebak pola "N nama diikuti
    /// N harga") rapuh — begitu ada baris yang gagal ke-OCR atau kepotong,
    /// jumlahnya gak match lagi dan semua pairing geser.
    ///
    /// Pendekatan yang lebih benar: Vision juga ngasih tau POSISI tiap
    /// observation di gambar (`boundingBox`, normalized 0-1, origin
    /// KIRI-BAWAH). Baris yang secara visual SEJAJAR (rentang Y-nya saling
    /// tumpang tindih) itu SATU baris logis struk, gak peduli beberapa
    /// observation kepisah karena jarak horizontal (kolom) atau OCR yang
    /// kepotong. Kelompokkan berdasarkan itu, urutkan tiap kelompok dari
    /// kiri ke kanan (X ascending) sesuai posisi visual aslinya, gabung jadi
    /// 1 teks — baru proses macam biasa.
    ///
    /// Baris tanpa posisi valid (boundingBox == .zero, mis. dibuat manual di
    /// test) dilewati apa adanya, gak ikut dikelompokkan.
    private func groupIntoVisualRows(_ lines: [ReceiptTextLine]) -> [ReceiptTextLine] {
        var positioned = lines.filter { $0.boundingBox != .zero }
        let unpositioned = lines.filter { $0.boundingBox == .zero }
        guard !positioned.isEmpty else { return lines }

        // Urutkan dari ATAS ke BAWAH gambar dulu. Origin Vision di kiri-bawah,
        // jadi Y makin besar = makin ke atas — urutkan descending.
        positioned.sort { $0.boundingBox.midY > $1.boundingBox.midY }

        // Baris yang overlap Y-nya JELAS (baris sama, cuma kepotong beberapa
        // observation — misal 1 kata kepotong 2 karena foto kurang tajam)
        // digabung dulu. Toleransi KECIL (30% tinggi baris) — struk padat
        // (baris rapat) bisa salah nyerempet baris tetangga kalau kelewat
        // longgar; ini cuma buat gabungin pecahan yang BENERAN sebaris,
        // bukan baris kolom yang cuma "berdekatan".
        var rows: [[ReceiptTextLine]] = []
        for line in positioned {
            if var lastRow = rows.last {
                let referenceHeight = lastRow.map(\.boundingBox.height).max() ?? line.boundingBox.height
                let referenceMidY = lastRow.map(\.boundingBox.midY).reduce(0, +) / CGFloat(lastRow.count)
                let tolerance = referenceHeight * 0.3
                if abs(line.boundingBox.midY - referenceMidY) <= tolerance {
                    lastRow.append(line)
                    rows[rows.count - 1] = lastRow
                    continue
                }
            }
            rows.append([line])
        }

        var mergedRows: [ReceiptTextLine] = rows.map { row in
            let sortedRow = row.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
            guard sortedRow.count > 1 else { return sortedRow[0] }
            let text = sortedRow.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: " ")
            let minConfidence = sortedRow.map(\.confidence).min() ?? sortedRow[0].confidence
            let unionBox = sortedRow.dropFirst().reduce(sortedRow[0].boundingBox) { $0.union($1.boundingBox) }
            return ReceiptTextLine(text: text, confidence: minConfidence, page: sortedRow[0].page, boundingBox: unionBox)
        }

        // Struk tabel (kolom "Item | Qty | Total" dengan jarak lebar antar
        // kolom) sering TIDAK sejajar Y persis antara nama dan harganya
        // (harga punya offset vertikal konsisten dari namanya, gara-gara
        // baseline font/rendering PDF-nya) — overlap-Y di atas gagal
        // nyatuin mereka. Untuk kasus ini, deteksi dulu apakah struknya
        // "berkolom": kalau ada beberapa baris "nama polos tanpa angka" DAN
        // beberapa baris "angka polos tanpa huruf" yang X-nya jelas terpisah
        // (nama konsisten di X kecil/kiri, angka konsisten di X besar/kanan),
        // pasangkan mereka index-ke-index berdasarkan URUTAN VERTIKAL
        // masing-masing kolom (bukan asumsi Y sejajar).
        //
        // PENTING: pairing ini dilakukan TERPISAH untuk (1) baris ITEM
        // (sebelum label ringkasan finansial pertama muncul) dan (2) baris
        // RINGKASAN (dari label ringkasan pertama sampai akhir). Baris
        // "Subtotal"/"Total"/dst adalah PENANDA BATAS yang jelas — semua
        // baris sebelumnya pasti item, semua sesudahnya pasti ringkasan.
        // Kalau keduanya dipasangkan dalam SATU pool campur, jumlah item vs
        // jumlah label ringkasan yang kebetulan sama bisa bikin pairing
        // nyerempet salah — motong scope di sini menghilangkan risiko itu
        // sama sekali, bukan cuma kebetulan benar di satu kasus struk.
        // Titik potong ditentukan dari POSISI (Y), bukan index array —
        // array ini urutannya interleaved by Y (angka & nama bisa gantian,
        // karena angka biasanya punya offset Y sedikit lebih tinggi dari
        // pasangan labelnya). Titik potong = PERSIS DI TENGAH antara Y baris
        // nama/label SUMMARY PERTAMA yang ketemu dan Y baris SEBELUM itu
        // (baris terakhir yang bukan summary — biasanya nama item terakhir).
        // Baris apapun (nama ATAU angka) dengan Y di atas titik tengah itu
        // masuk section ITEM; di bawahnya masuk section SUMMARY. Ini gak
        // butuh angka toleransi yang dikalibrasi dari kasus tertentu — cuma
        // pakai posisi relatif dua baris yang sudah pasti diketahui perannya.
        guard let summaryLabelIndex = mergedRows.firstIndex(where: { line in
            summaryKind(in: line.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) != nil
        }) else {
            mergedRows = pairColumnsByPosition(mergedRows)
            return mergedRows + unpositioned
        }

        // Patokan "batas atas" bukan sembarang baris sebelum index label
        // summary pertama (bisa aja itu justru angka PASANGAN summary itu
        // sendiri, yang Y-nya sedikit lebih tinggi — persis kasus "614,000"
        // muncul sebelum "SUBTOTAL" dalam urutan Y). Patokan yang aman: Y
        // dari NAMA ITEM (bukan angka) TERAKHIR — baris nama polos dengan Y
        // tertinggi yang MASIH lebih rendah dari smua baris SEBELUM label
        // summary itu sendiri. Kalau gak ketemu (struk cuma summary doang,
        // gak ada item), pakai Y label summary itu sendiri sebagai fallback.
        let summaryLabelY = mergedRows[summaryLabelIndex].boundingBox.midY
        let lastItemNameY = mergedRows[..<summaryLabelIndex]
            .filter { isBareNameLine($0.text) }
            .map(\.boundingBox.midY)
            .min()
        let cutoffY = lastItemNameY.map { ($0 + summaryLabelY) / 2 } ?? summaryLabelY

        let itemRows = mergedRows.filter { $0.boundingBox.midY > cutoffY }
        var summaryRows = mergedRows.filter { $0.boundingBox.midY <= cutoffY }

        // FOOTER EXCLUSION: apa pun yang posisinya di BAWAH baris "TOTAL"
        // (metode pembayaran "BNI VISA", "Signature:", "Name:", dst) bukan
        // bagian dari struk belanja sama sekali - itu catatan kaki. Bukan
        // dicek lewat pattern/keyword (bisa nambah terus gak abis-abis),
        // tapi lewat POSISI: cari baris label "TOTAL" (bukan subtotal/pajak/
        // service - total adalah baris finansial paling bawah yang valid),
        // baris apa pun dengan Y lebih rendah dari itu dibuang total, gak
        // diproses jadi item ATAU summary, apapun isinya.
        if let totalLabelY = summaryRows
            .filter({ summaryKind(in: $0.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) == .total })
            .map(\.boundingBox.midY)
            .max() {
            let totalRowHeight = summaryRows
                .first(where: { summaryKind(in: $0.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) == .total })?
                .boundingBox.height ?? 0
            // toleransi setengah tinggi baris biar baris TOTAL & angka
            // pasangannya sendiri (Y-nya bisa beda dikit) gak ikut kebuang
            let footerCutoffY = totalLabelY - (totalRowHeight * 0.5)
            summaryRows = summaryRows.filter { $0.boundingBox.midY >= footerCutoffY }
        }

        let itemSection = pairColumnsByPosition(itemRows)
        let summarySection = pairColumnsByPosition(summaryRows)
        mergedRows = itemSection + summarySection

        return mergedRows + unpositioned
    }

    /// Deteksi & gabungkan pola "kolom nama" + "kolom angka" berdasarkan
    /// posisi X, dipasangkan berurutan sesuai posisi Y masing-masing kolom
    /// (bukan overlap Y antar kolom, yang bisa meleset kalau ada offset
    /// vertikal konsisten antara font nama dan font angka).
    private func pairColumnsByPosition(_ rows: [ReceiptTextLine]) -> [ReceiptTextLine] {
        // Kandidat "kolom nama": baris ada huruf, TANPA angka sama sekali.
        // Kandidat "kolom angka": baris angka murni (boleh ada Rp/titik/koma).
        let nameCandidates = rows.filter { isBareNameLine($0.text) }
        let amountCandidates = rows.filter { bareAmount(in: $0.text) != nil }

        // Minimal butuh beberapa baris di kedua sisi buat dianggap "struk
        // berkolom" — 1-2 kebetulan gak cukup bukti, biarkan jalur normal
        // (nempel per baris / pendingSlots fallback) yang menangani.
        guard nameCandidates.count >= 2, amountCandidates.count >= 2 else { return rows }

        // Kedua kandidat harus SECARA KONSISTEN terpisah di sumbu X (nama di
        // kiri, angka di kanan) — kalau ada overlap X yang signifikan,
        // kemungkinan ini bukan struk kolom (nama & angka nempel senormalnya
        // di baris yang sama), jangan dipaksa dipasangkan.
        let nameMaxX = nameCandidates.map(\.boundingBox.maxX).max() ?? 0
        let amountMinX = amountCandidates.map(\.boundingBox.minX).min() ?? 1
        guard nameMaxX <= amountMinX else { return rows }

        // Urutkan masing-masing "kolom" dari atas ke bawah (Y descending,
        // origin kiri-bawah), lalu pasangkan index-ke-index. Kalau jumlahnya
        // gak sama, cuma pasangkan sepanjang yang lebih pendek — sisanya
        // dibiarkan apa adanya (nanti diproses jalur biasa/fallback).
        let sortedNames = nameCandidates.sorted { $0.boundingBox.midY > $1.boundingBox.midY }
        let sortedAmounts = amountCandidates.sorted { $0.boundingBox.midY > $1.boundingBox.midY }
        let pairCount = min(sortedNames.count, sortedAmounts.count)

        var pairedIDs = Set<UUID>()
        var replacement: [UUID: ReceiptTextLine] = [:]
        for i in 0..<pairCount {
            let nameLine = sortedNames[i]
            let amountLine = sortedAmounts[i]
            pairedIDs.insert(nameLine.id)
            pairedIDs.insert(amountLine.id)
            let mergedText = nameLine.text.trimmingCharacters(in: .whitespacesAndNewlines)
                + " " + amountLine.text.trimmingCharacters(in: .whitespacesAndNewlines)
            replacement[nameLine.id] = ReceiptTextLine(
                text: mergedText,
                confidence: min(nameLine.confidence, amountLine.confidence),
                page: nameLine.page,
                boundingBox: nameLine.boundingBox.union(amountLine.boundingBox)
            )
        }

        // Bangun ulang array: baris nama yang dipasangkan diganti versi
        // gabungan; baris angka yang udah "dipakai" dihapus (sudah nempel ke
        // nama pasangannya); baris lain (gak ke-pair) dipertahankan apa adanya.
        return rows.compactMap { line -> ReceiptTextLine? in
            if let merged = replacement[line.id] { return merged }
            if pairedIDs.contains(line.id) { return nil }
            return line
        }
    }

    // MARK: - Body parsing

    private struct BodyResult {
        var items: [ParsedReceiptItem] = []
        var subtotal: Int64?
        var discount: Int64 = 0
        var tax: Int64 = 0
        var service: Int64 = 0
        var total: Int64?
    }

    /// Satu "slot" yang butuh dipasangkan ke sebuah angka nanti: entah nama
    /// item (butuh 1 harga) atau label ringkasan finansial (butuh 1 angka).
    private enum PendingSlot {
        case itemName(ReceiptTextLine)
        case summary(SummaryKind)
    }

    private func parseBody(_ body: [ReceiptTextLine]) -> BodyResult {
        var result = BodyResult()

        // Vision OCR di beberapa struk (layout tabel bergaris) misahin SEMUA
        // "label" (nama item + label ringkasan kayak Subtotal/PPN/Total) jadi
        // satu blok teks duluan, lalu SEMUA "angka" (quantity, harga item,
        // harga ringkasan) jadi blok terpisah belakangan — beda dari struk
        // biasa yang nama+harga nempel dalam 1 baris ("Nasi Goreng 20.000").
        //
        // Untuk nangani dua-duanya: baris yang PUNYA angka nempel langsung
        // diproses (format biasa). Baris yang CUMA label (nama item TANPA
        // angka, atau label ringkasan TANPA angka) masuk antrian `pendingSlots`
        // sesuai urutan kemunculan aslinya. Marker quantity murni ("x2")
        // dicatat ke antrian `pendingQuantities` terpisah, karena posisinya
        // selalu nempel tepat setelah nama-nama item, bukan di blok angka
        // paling akhir bersama harga. Baris angka murni yang TERSISA (gak
        // ke-pakai sebagai bagian baris berlabel) dipasangkan ke slot
        // pertama yang masih nunggu di `pendingSlots`, berurutan.
        var pendingSlots: [PendingSlot] = []
        var pendingQuantities: [Int] = []

        for line in body {
            let cleaned = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { continue }
            let normalized = cleaned.lowercased()

            // 1) Label ringkasan finansial, dengan atau tanpa angka nempel.
            if let summary = summaryKind(in: normalized) {
                if let amount = trailingAmount(in: cleaned) {
                    apply(summary, amount: amount, to: &result)
                } else {
                    pendingSlots.append(.summary(summary))
                }
                continue
            }

            // 2) Metadata struk yang harus dibuang total (bukan item, bukan
            //    ringkasan, gak butuh slot angka apapun).
            if Self.ignoredWords.contains(where: normalized.contains) { continue }

            // 3) Marker quantity murni ("x2") — hanya dianggap qty kalau ada
            //    slot nama item yang lagi nunggu qty (mencegah salah tangkap
            //    di tempat lain).
            if let qty = bareQuantity(in: cleaned), pendingSlots.contains(where: { if case .itemName = $0 { true } else { false } }) {
                pendingQuantities.append(qty)
                continue
            }

            // 4) Baris tanggal/kode/nomor panjang polos — dibuang.
            if looksLikeDateOrCode(cleaned) { continue }

            // 5) Baris nama item + harga NEMPEL dalam 1 baris (format biasa).
            //    Field administratif berlabel ("Rcot#:A18000", "DP: Sat1")
            //    dikecualikan di sini juga — kalau enggak, angka yang
            //    nempel di value field itu (kode struk, dsb) bisa lolos
            //    dianggap harga item.
            if !looksLikeLabeledField(cleaned),
               let amount = trailingAmount(in: cleaned), amount > 0, amount < Self.maxPlausibleItemPrice,
               let name = itemName(from: cleaned), name.count >= 2 {
                result.items.append(.init(
                    name: name,
                    quantity: quantity(in: cleaned),
                    totalPrice: amount,
                    sourceLineID: line.id,
                    hasLowConfidence: line.hasLowConfidence
                ))
                continue
            }

            // 6) Baris nama polos TANPA angka sama sekali — kandidat nama
            //    item di format kolom, masuk antrian nunggu harga.
            //
            //    Foto struk yang kurang tajam/miring kadang bikin Vision
            //    misahin SATU nama item jadi 2 potongan baris (mis. "Nasi
            //    Ijo" kebaca "Nas i" lalu "Ijo" terpisah, potongan kedua
            //    biasanya pendek dan/atau confidence-nya rendah). Kalau baris
            //    sekarang match ciri "potongan sambungan" DAN slot TERAKHIR
            //    yang lagi nunggu juga sebuah nama item, gabungkan ke nama
            //    itu alih-alih dianggap item baru — supaya jumlah slot nama
            //    tetap sejalan dengan jumlah harga yang beneran ada di struk.
            if isBareNameLine(cleaned) {
                if looksLikeContinuationFragment(cleaned, hasLowConfidence: line.hasLowConfidence),
                   case .itemName(let previousLine)? = pendingSlots.last {
                    let mergedText = previousLine.text.trimmingCharacters(in: .whitespacesAndNewlines) + " " + cleaned
                    let mergedLine = ReceiptTextLine(
                        text: mergedText,
                        confidence: min(previousLine.confidence, line.confidence),
                        page: previousLine.page
                    )
                    pendingSlots[pendingSlots.count - 1] = .itemName(mergedLine)
                    continue
                }
                pendingSlots.append(.itemName(line))
                continue
            }

            // 7) Baris angka murni — pasangkan ke slot pertama yang nunggu.
            if let amount = bareAmount(in: cleaned), !pendingSlots.isEmpty {
                switch pendingSlots.removeFirst() {
                case .itemName(let nameLine):
                    guard amount > 0, amount < Self.maxPlausibleItemPrice else { continue }
                    let qty = pendingQuantities.isEmpty ? 1 : pendingQuantities.removeFirst()
                    result.items.append(.init(
                        name: nameLine.text.trimmingCharacters(in: .whitespacesAndNewlines),
                        quantity: qty,
                        totalPrice: amount,
                        sourceLineID: nameLine.id,
                        hasLowConfidence: nameLine.hasLowConfidence || line.hasLowConfidence
                    ))
                case .summary(let kind):
                    apply(kind, amount: amount, to: &result)
                }
                continue
            }

            // Gak match apapun (baris kosong makna, sisa noise) — dibuang.
        }

        return result
    }

    private func apply(_ kind: SummaryKind, amount: Int64, to result: inout BodyResult) {
        switch kind {
        case .subtotal: if result.subtotal == nil { result.subtotal = amount }
        case .discount: result.discount = max(result.discount, amount)
        case .tax: result.tax = max(result.tax, amount)
        case .service: result.service = max(result.service, amount)
        case .total: result.total = amount
        case .ignoredWithAmount: break
        }
    }

    // MARK: - Line-level helpers

    private func summaryKind(in text: String) -> SummaryKind? {
        Self.summaryKeywords.first { entry in entry.words.contains(where: text.contains) }?.kind
    }

    private func trailingAmount(in text: String) -> Int64? {
        let pattern = #"(?:rp\.?\s*)?(-?[0-9][0-9.,]*[0-9]|-?[0-9])(?:\s*)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text)
        else { return nil }
        let digits = text[range].filter(\.isNumber)
        return Int64(digits)
    }

    private func itemName(from text: String) -> String? {
        let withoutAmount = text.replacingOccurrences(
            of: #"\s+(?:rp\.?\s*)?-?[0-9][0-9.,]*$"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        // Qty di DEPAN nama, nempel harga: "2x Martabak Original 40.000" —
        // pola lama, dipertahankan.
        let withoutLeadingQuantity = withoutAmount.replacingOccurrences(
            of: #"^\s*[0-9]+\s*[xX@]\s*(?:rp\.?\s*)?[0-9][0-9.,]*\s*"#,
            with: "",
            options: .regularExpression
        )
        // Qty di BELAKANG nama (format kolom Pawoon dkk yang sudah digabung
        // groupIntoVisualRows): "Martabak Original x2 40.000" — "x2" nempel
        // di ujung nama, SEBELUM harga (harga sendiri sudah dibuang di atas).
        let withoutTrailingQuantity = withoutLeadingQuantity.replacingOccurrences(
            of: #"\s+[xX@]\s*[0-9]{1,2}\s*$"#,
            with: "",
            options: .regularExpression
        )
        let cleaned = withoutTrailingQuantity.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard cleaned.rangeOfCharacter(from: .letters) != nil else { return nil }
        return cleaned
    }

    private func quantity(in text: String) -> Int {
        // Qty di depan: "2x Nama ..."
        let leadingPattern = #"^\s*([0-9]{1,2})\s*[xX@]"#
        if let regex = try? NSRegularExpression(pattern: leadingPattern),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range(at: 1), in: text),
           let value = Int(text[range]), value > 0 {
            return value
        }
        // Qty di belakang nama, sebelum harga: "Nama ... x2 40.000"
        let trailingPattern = #"[xX@]\s*([0-9]{1,2})\s*(?:[0-9][0-9.,]*)?\s*$"#
        if let regex = try? NSRegularExpression(pattern: trailingPattern),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range(at: 1), in: text),
           let value = Int(text[range]), value > 0 {
            return value
        }
        return 1
    }

    private func looksLikeMerchant(_ text: String) -> Bool {
        text.count >= 3 && text.count <= 60 && text.rangeOfCharacter(from: .letters) != nil
    }

    /// Baris kayak "Tanggal : 2017-07-23 08:45:34" atau nomor invoice/kode
    /// struk panjang — BUKAN item, walau lolos filter keyword (locale lain)
    /// atau punya "angka di ujung" yang keliatan kayak harga.
    private func looksLikeDateOrCode(_ text: String) -> Bool {
        let datePattern = #"\d{1,4}[-/]\d{1,2}[-/]\d{1,4}|\d{1,2}:\d{2}(:\d{2})?"#
        if text.range(of: datePattern, options: .regularExpression) != nil { return true }

        // Angka panjang polos (nomor invoice/kode struk/GST), gak ada digit
        // pemisah ribuan (titik/koma) yang biasanya nempel di harga.
        let digitsOnly = text.filter(\.isNumber)
        if digitsOnly.count >= 9, !text.contains(","), !text.contains(".") { return true }

        return false
    }

    /// Baris nama item "polos": ada huruf, TANPA angka sama sekali, dan
    /// BUKAN field administratif berlabel (lihat `looksLikeLabeledField`).
    private func isBareNameLine(_ text: String) -> Bool {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.rangeOfCharacter(from: .letters) != nil else { return false }
        guard cleaned.rangeOfCharacter(from: .decimalDigits) == nil else { return false }
        guard !looksLikeLabeledField(cleaned) else { return false }
        return cleaned.count >= 2 && cleaned.count <= 60
    }

    /// Baris berpola "Label: value" atau "Label#: value" (mis. "DP: Sat1",
    /// "Rcot#:A18000", "POS: JKL", "No. Meja: 3") — field administratif
    /// struk, BUKAN nama item. Nama item beneran ("Bola Bola Susu", "Nasi
    /// Ijo") gak pernah punya tanda titik dua atau pagar sebelum sisa
    /// teksnya. Dicek terpisah dari `ignoredWords`/keyword karena polanya
    /// STRUKTURAL (bentuk teksnya), bukan soal kata kunci spesifik — jadi
    /// tetap kena walau labelnya belum pernah kita daftar sebelumnya (mis.
    /// "Rcot#" yang sama sekali bukan kata yang lazim, tapi polanya jelas).
    private func looksLikeLabeledField(_ text: String) -> Bool {
        let pattern = #"^[A-Za-z][A-Za-z0-9 .]{0,20}#?\s*:"#
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    /// Ciri "potongan nama item yang kepisah gara-gara OCR" (foto struk
    /// kurang tajam/miring bikin 1 kata kebaca jadi 2 baris terpisah, mis.
    /// "Nasi Ijo" -> "Nas i" lalu "Ijo"): baris PENDEK (<=4 karakter, jadi
    /// gak akan salah nangkep nama item beneran yang emang pendek dan
    /// independen kayak "Nasi") ATAU confidence OCR-nya rendah. Cuma dipakai
    /// SETELAH `isBareNameLine` konfirmasi baris ini emang kandidat nama.
    private func looksLikeContinuationFragment(_ text: String, hasLowConfidence: Bool) -> Bool {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.count <= 4 || hasLowConfidence
    }

    /// Baris quantity murni: "x2", "x1", "@3".
    private func bareQuantity(in text: String) -> Int? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^[xX@]\s*([0-9]{1,2})$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned)),
              let range = Range(match.range(at: 1), in: cleaned),
              let value = Int(cleaned[range]), value > 0
        else { return nil }
        return value
    }

    /// Baris harga/angka murni: angka doang (boleh ada "Rp"/titik/koma ribuan),
    /// gak ada huruf lain.
    private func bareAmount(in text: String) -> Int64? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^(?:rp\.?\s*)?([0-9][0-9.,]*)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned)),
              let range = Range(match.range(at: 1), in: cleaned)
        else { return nil }
        let digits = cleaned[range].filter(\.isNumber)
        return Int64(digits)
    }
}
