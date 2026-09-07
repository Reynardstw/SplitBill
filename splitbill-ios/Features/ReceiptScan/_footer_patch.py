import re

path = "/Users/rey/Documents/ChatGPT/splitbill/splitbill-ios/Features/ReceiptScan/ReceiptParser.swift"
with open(path, "r") as f:
    content = f.read()

old = """        let itemRows = mergedRows.filter { $0.boundingBox.midY > cutoffY }
        let summaryRows = mergedRows.filter { $0.boundingBox.midY <= cutoffY }

        let itemSection = pairColumnsByPosition(itemRows)
        let summarySection = pairColumnsByPosition(summaryRows)
        mergedRows = itemSection + summarySection

        return mergedRows + unpositioned
    }"""

assert old in content, "anchor block not found"

new = """        let itemRows = mergedRows.filter { $0.boundingBox.midY > cutoffY }
        var summaryRows = mergedRows.filter { $0.boundingBox.midY <= cutoffY }

        // FOOTER EXCLUSION: apa pun yang posisinya di BAWAH baris "TOTAL"
        // (metode pembayaran "BNI VISA", "Signature:", "Name:", dst) bukan
        // bagian dari struk belanja sama sekali — itu catatan kaki. Bukan
        // dicek lewat pattern/keyword (bisa nambah terus gak abis-abis),
        // tapi lewat POSISI: cari baris label "TOTAL" (bukan subtotal/pajak/
        // service — total adalah baris finansial paling bawah yang valid),
        // baris apa pun dengan Y lebih rendah dari itu dibuang total, gak
        // diproses jadi item ATAU summary, apapun isinya.
        if let totalLabelY = summaryRows
            .filter({ summaryKind(in: $0.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) == .total })
            .map(\\.boundingBox.midY)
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
    }"""

content = content.replace(old, new)
with open(path, "w") as f:
    f.write(content)
print("OK")
