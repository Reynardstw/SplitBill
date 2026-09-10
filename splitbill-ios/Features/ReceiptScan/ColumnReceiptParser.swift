import CoreGraphics
import Foundation

/// Parser struk berbasis posisi kolom, bukan tebakan kata.
///
/// Pendekatan lama (`ReceiptParser`) menganggap "baris apa pun yang ada angkanya
/// di ujung" sebagai item, lalu menyaring sampah dengan daftar kata terlarang.
/// Daftar itu tidak pernah selesai: tiap struk baru membocorkan kata baru.
///
/// Pengamatan dari struk asli: nominal uang selalu rata kanan pada satu atau dua
/// posisi x yang konsisten, dan nama barang selalu mulai di kolom paling kiri.
/// Alamat, nomor telepon, nomor invoice, dan footer tidak pernah punya angka di
/// kolom harga. Jadi kolomnya yang dipakai sebagai saringan -- bukan kosakatanya.
struct ColumnReceiptParser: Sendable {
    struct Candidate: Equatable, Sendable {
        let name: String
        let amount: Int64
        let quantity: Int
        let sourceLineID: UUID
        let hasLowConfidence: Bool
    }

    struct Outcome: Equatable, Sendable {
        var items: [Candidate] = []
        var priceColumnX: CGFloat?
        /// Baris yang punya angka di kolom harga tapi namanya kosong, atau
        /// sebaliknya. Berguna untuk melihat apa yang terlewat saat menala.
        var unmatched: [String] = []
    }

    /// Kata yang menandai daftar item sudah habis. Berbeda dari daftar kata
    /// terlarang: ini cuma satu penanda berhenti, bukan saringan per baris.
    private static let stopMarkers = [
        "sub total", "subtotal", "grand total", "total sales", "total bayar",
        "total discount", "amount due"
    ]

    private static let minimumAmount: Int64 = 100
    private static let maximumAmount: Int64 = 50_000_000

    /// Toleransi vertikal saat memasangkan nama dengan harga, dalam satuan
    /// tinggi baris. OCR sering menggeser sedikit antara kolom kiri dan kanan.
    private static let rowTolerance: CGFloat = 0.6

    /// Seberapa dekat dua angka harus berada agar dianggap satu kolom.
    private static let columnTolerance: CGFloat = 0.08

    func parse(lines: [ReceiptTextLine]) -> Outcome {
        let usable = lines.filter { $0.boundingBox != .zero }
        guard usable.count >= 4 else { return .init() }

        // Bagian ringkasan dibuang LEBIH DULU, sebelum kolom dipilih. Kalau
        // tidak, angka Sub Total / Grand Total ikut menentukan letak kolom --
        // dan pada struk yang ringkasannya lebih menjorok ke kiri daripada
        // kolom harga, kelompok yang salah justru menang karena jumlahnya lebih
        // banyak.
        // Vision memakai sumbu Y yang naik ke atas: 0 di bawah, 1 di atas.
        // Ringkasan ada di bawah daftar item, jadi batas yang benar adalah
        // tepi ATAS penanda tertinggi, dan yang disimpan adalah baris di ATASNYA.
        let stopY = summaryTopEdge(in: usable)
        let itemArea = usable.filter { line in
            guard let stopY else { return true }
            return line.boundingBox.midY > stopY
        }
        guard itemArea.count >= 2 else { return .init() }

        let amounts = itemArea.compactMap { line -> (line: ReceiptTextLine, value: Int64)? in
            guard let value = soleAmount(in: line.text) else { return nil }
            return (line, value)
        }
        guard !amounts.isEmpty else { return .init() }

        // Kolom harga = kluster x terpadat. Kalau struk punya kolom Price dan
        // Total sekaligus, yang dipakai adalah yang paling kanan, karena itu
        // yang sudah dikali kuantitas.
        // Kuantitas ("1", "2", "4") juga berdiri sendiri sebagai angka dan
        // kadang tercetak di pinggir kanan. Hanya nominal berdigit banyak yang
        // boleh menentukan letak kolom harga.
        let columnVoters = amounts
            .filter { $0.value >= Self.minimumAmount }
            .map { $0.line.boundingBox.maxX }
        guard let priceColumnX = rightmostDenseColumn(of: columnVoters) else {
            return .init()
        }

        var outcome = Outcome()
        outcome.priceColumnX = priceColumnX

        let nameColumnX = leftEdge(of: itemArea)

        for (line, value) in amounts {
            guard abs(line.boundingBox.maxX - priceColumnX) <= Self.columnTolerance else { continue }
            guard value >= Self.minimumAmount, value <= Self.maximumAmount else { continue }

            guard let nameLine = nameLine(for: line, in: itemArea, nameColumnX: nameColumnX) else {
                outcome.unmatched.append("harga tanpa nama: \(line.text)")
                continue
            }

            let name = nameLine.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard name.count >= 2, name.rangeOfCharacter(from: .letters) != nil else {
                outcome.unmatched.append("nama tidak layak: \(name) <- \(line.text)")
                continue
            }

            outcome.items.append(.init(
                name: name,
                amount: value,
                quantity: 1,
                sourceLineID: nameLine.id,
                hasLowConfidence: nameLine.hasLowConfidence || line.hasLowConfidence
            ))
        }

        return outcome
    }

    /// Baris nama = teks paling kiri yang sejajar vertikal dengan barisan harga.
    private func nameLine(
        for priceLine: ReceiptTextLine,
        in lines: [ReceiptTextLine],
        nameColumnX: CGFloat
    ) -> ReceiptTextLine? {
        let tolerance = max(priceLine.boundingBox.height, 0.01) * Self.rowTolerance
        return lines
            .filter { candidate in
                guard candidate.id != priceLine.id else { return false }
                guard abs(candidate.boundingBox.midY - priceLine.boundingBox.midY) <= tolerance else { return false }
                // Harus di kiri harga, dan mulai dekat tepi kiri struk.
                guard candidate.boundingBox.minX < priceLine.boundingBox.minX else { return false }
                guard candidate.boundingBox.minX - nameColumnX <= Self.columnTolerance * 2 else { return false }
                return soleAmount(in: candidate.text) == nil
            }
            .min { $0.boundingBox.minX < $1.boundingBox.minX }
    }

    private func leftEdge(of lines: [ReceiptTextLine]) -> CGFloat {
        let edges = lines.map(\.boundingBox.minX).sorted()
        guard !edges.isEmpty else { return 0 }
        // Kuartil bawah, bukan minimum -- satu baris nyasar tidak menggeser acuan.
        return edges[edges.count / 4]
    }

    /// Tepi atas blok ringkasan.
    ///
    /// Sebuah struk bisa punya beberapa penanda (SUB TOTAL, TOTAL DISCOUNT,
    /// TOTAL SALES). Yang dicari adalah yang paling atas -- nilai `maxY`
    /// terbesar -- karena semua yang di bawahnya bukan lagi daftar barang.
    private func summaryTopEdge(in lines: [ReceiptTextLine]) -> CGFloat? {
        lines
            .filter { line in
                let normalized = line.text.lowercased()
                return Self.stopMarkers.contains(where: normalized.contains)
            }
            .map(\.boundingBox.maxY)
            .max()
    }

    /// Kluster terpadat, diambil yang paling kanan kalau ada beberapa yang sama padat.
    private func rightmostDenseColumn(of positions: [CGFloat]) -> CGFloat? {
        guard !positions.isEmpty else { return nil }
        var best: (center: CGFloat, count: Int)?
        for position in positions {
            let members = positions.filter { abs($0 - position) <= Self.columnTolerance }
            let center = members.reduce(0, +) / CGFloat(members.count)
            if let current = best {
                if members.count > current.count || (members.count == current.count && center > current.center) {
                    best = (center, members.count)
                }
            } else {
                best = (center, members.count)
            }
        }
        guard let best, best.count >= 2 else { return nil }
        return best.center
    }

    /// Angka uang yang berdiri sendiri di dalam sebuah baris.
    ///
    /// Sengaja menolak baris yang isinya campur teks dan angka (misal
    /// "Order NO:2623"), karena kolom harga yang benar hampir selalu berisi
    /// angka saja. Huruf nyasar di ujung -- akibat cetakan termal yang pudar,
    /// seperti "8,00g" atau "22.00f" -- tetap diterima.
    private func soleAmount(in text: String) -> Int64? {
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned = cleaned.replacingOccurrences(of: "Rp", with: "", options: .caseInsensitive)
        cleaned = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: ": "))

        let isNegative = cleaned.hasPrefix("-")
        if isNegative { cleaned.removeFirst() }
        cleaned = cleaned.trimmingCharacters(in: .whitespaces)

        // Buang satu huruf sampah di ujung kanan, hasil OCR kertas termal.
        while let last = cleaned.last, last.isLetter || "฿号%".contains(last) {
            cleaned.removeLast()
        }

        let digits = cleaned.filter(\.isNumber)
        guard !digits.isEmpty else { return nil }

        // Selain digit, hanya pemisah ribuan/desimal yang boleh ada.
        let allowed = CharacterSet(charactersIn: "0123456789.,")
        guard cleaned.unicodeScalars.allSatisfy({ allowed.contains($0) || $0 == " " }) else { return nil }
        guard digits.count >= 3 else { return nil }

        // Pada struk rupiah, koma dan titik selalu pemisah ribuan -- tidak
        // pernah desimal. Memperlakukannya sebagai desimal membuat "16,00"
        // (yang seharusnya 16.000, dengan digit terakhir hilang saat OCR)
        // terbaca sebagai 1.600.
        guard let value = Int64(digits) else { return nil }
        return isNegative ? -value : value
    }
}
