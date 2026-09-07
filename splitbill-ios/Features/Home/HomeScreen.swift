import SwiftUI

/// Home screen — ringkasan "You're owed" / "You owe" + daftar Recent Bills
/// lintas semua grup. Struktur & warna mengikuti mockup Figma
/// (frame "Home page", node Frame 9 / Nav Bar / Frame 10 / Segmented Control / Bill Card).
/// Data "Recent Bills" dishare 1:1 dengan Activity tab lewat `RecentBillsViewModel`
/// (lihat `model.bills` dan `ActivityScreen`).
struct HomeScreen: View {
    @State private var model: HomeViewModel
    @State private var showsNewBillFlow = false
    @Environment(AppRouter.self) private var router
    private let groupClient: any GroupClient
    private let friendshipClient: any FriendshipClient
    private let expenseClient: any ExpenseClient
    private let receiptImporter: any ReceiptImporter

    init(
        displayName: String,
        groupClient: any GroupClient,
        friendshipClient: any FriendshipClient,
        expenseClient: any ExpenseClient,
        meClient: any MeClient,
        receiptImporter: any ReceiptImporter
    ) {
        _model = State(initialValue: .init(
            displayName: displayName,
            groupClient: groupClient,
            meClient: meClient
        ))
        self.groupClient = groupClient
        self.friendshipClient = friendshipClient
        self.expenseClient = expenseClient
        self.receiptImporter = receiptImporter
    }

    var body: some View {
        VStack(spacing: 14) {
            header
                .padding(.horizontal, 16)
                .padding(.top, 16)
            summaryCards
                .padding(.horizontal, 16)
            // Statis di atas seperti summaryCards/filterSegments -- BUKAN
            // bagian dari List "Recent Bills" di bawah, supaya selalu
            // kelihatan tanpa perlu scroll. Disembunyikan total (termasuk
            // judulnya) kalau tidak ada bill yang perlu di-Accept/Reject.
            if !model.bills.incomingBills.isEmpty {
                incomingBillsSection
                    .padding(.horizontal, 16)
            }
            filterSegments
                .padding(.horizontal, 16)
            recentBillsList
        }
        .background(Color.homeBackground)
        .task {
            if model.bills.recentBills.isEmpty { await model.bills.load() }
        }
        // Sheet pertama & satu-satunya yang dibuka langsung dari tombol "+":
        // form bill (judul + item) tanpa grup/participant dulu. Sheet pilih
        // grup baru muncul (menempel di atas, lihat NewBillFlowScreen) saat
        // user menekan "Add Participant" di dalamnya.
        .sheet(isPresented: $showsNewBillFlow) {
            NewBillFlowScreen(
                groupClient: groupClient,
                friendshipClient: friendshipClient,
                expenseClient: expenseClient,
                receiptImporter: receiptImporter,
                onCreated: { expense in
                    // Tutup sheet form dulu, BARU push ke detail -- expense
                    // yang baru dibuat harus langsung kebuka, sama seperti
                    // kalau user nge-tap bill dari daftar Recent Bills (baris
                    // 179 di file ini), bukan cuma balik ke Home tanpa
                    // konfirmasi visual apa pun bahwa bill-nya sudah jadi.
                    // Delay kecil supaya animasi dismiss sheet sempat
                    // selesai sebelum NavigationStack push -- push yang
                    // dipaksakan bersamaan dengan dismiss sheet bisa bikin
                    // transisi keduanya tabrakan/keliatan aneh.
                    showsNewBillFlow = false
                    Task {
                        try? await Task.sleep(for: .milliseconds(400))
                        router.navigate(to: .expense(expense.id))
                    }
                }
            )
        }
    }

    // MARK: - Nav Bar

    private var header: some View {
        HStack(alignment: .bottom, spacing: 10) {
            HStack(spacing: 6) {
                Text("Hai \(model.displayName)")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.black)
                // SF Symbol dipakai alih-alih emoji mentah supaya renderingnya
                // konsisten di semua device/simulator (tidak bergantung pada
                // emoji font glyph yang kadang belum ter-load di build fresh).
                Image(systemName: "hand.wave.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Color(hex: "#FFCC00"))
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Hai \(model.displayName)")
            Spacer()
            Button {
                showsNewBillFlow = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Color(white: 0.1))
                    .frame(width: 50, height: 50)
            }
            .buttonStyle(.plain)
            // Liquid Glass asli (iOS 26+, lihat deployment target project).
            // `.regular` tanpa `.tint()` supaya warnanya netral abu-abu tipis,
            // konsisten dengan mockup Figma (bukan warna accent sistem).
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("Tambah bill baru")
        }
        .padding(10)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color(hex: "#D9D9DC"))
                .frame(height: 1)
        }
    }

    // MARK: - Summary cards

    private var summaryCards: some View {
        HStack(spacing: 10) {
            SummaryCard(
                title: "You're owed",
                amount: model.bills.youAreOwedTotal,
                tint: Color(hex: "#0FC63D"),
                iconBackground: Color(hex: "#B4EFC2"),
                systemImage: "arrow.down"
            )
            SummaryCard(
                title: "You owe",
                amount: model.bills.youOweTotal,
                tint: Color(hex: "#FF3B30"),
                iconBackground: Color(hex: "#FFD9D6"),
                systemImage: "arrow.up"
            )
        }
    }

    // MARK: - Incoming bills

    /// Section statis (BUKAN di dalam List "Recent Bills" di bawah) buat
    /// bill yang pembuatnya sudah assign ke kita tapi belum kita
    /// Accept/Reject -- muncul di antara summary card dan segmented
    /// control, disembunyikan total kalau kosong (lihat pemanggilnya di
    /// `body`). Card di-scroll HORIZONTAL (bukan vertical list) supaya
    /// tidak makan tinggi layar walau incoming bill-nya banyak.
    private var incomingBillsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("Incoming Bills")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color(hex: "#6B6B70"))
                Text("!")
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(.black)
                    .frame(width: 16, height: 16)
                    .background(Circle().fill(Color(hex: "#FFCC00")))
            }
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(model.bills.incomingBills) { bill in
                        Button {
                            router.navigate(to: .expense(bill.id))
                        } label: {
                            RecentBillRow(bill: bill)
                                .frame(width: 260)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    // MARK: - Segmented control

    private var filterSegments: some View {
        HStack(spacing: 4) {
            ForEach(HomeFilter.allCases, id: \.self) { filter in
                Button {
                    withAnimation(.snappy(duration: 0.2)) { model.bills.selectedFilter = filter }
                } label: {
                    Text(filter.title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 3)
                        .background {
                            if model.bills.selectedFilter == filter {
                                Capsule().fill(.white)
                                    .shadow(color: .black.opacity(0.06), radius: 20, y: 2)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Capsule().fill(Color(hex: "#767680").opacity(0.12)))
    }

    // MARK: - Recent bills
    //
    // Ini satu-satunya bagian screen yang scroll (List). Header, summary card,
    // dan segmented control di atas tetap diam di layar — mengikuti pola HIG
    // (ringkasan penting tetap terlihat, hanya konten yang bisa panjang yang
    // digulir), dan pakai `List` (bukan VStack+ScrollView) supaya baris
    // di-render lazily saat daftar bill makin banyak.
    private var recentBillsList: some View {
        List {
            Section {
                if model.bills.filteredBills.isEmpty {
                    ContentUnavailableView(
                        "Belum ada bill",
                        systemImage: "receipt",
                        description: Text("Bill yang kamu ikuti bakal muncul di sini.")
                    )
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 24, leading: 0, bottom: 0, trailing: 0))
                } else {
                    ForEach(model.bills.filteredBills) { bill in
                        Button {
                            router.navigate(to: .expense(bill.id))
                        } label: {
                            RecentBillRow(bill: bill)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                    }
                }
            } header: {
                Text("Recent Bills")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color(hex: "#6B6B70"))
                    .textCase(nil)
                    .listRowInsets(EdgeInsets())
                    .padding(.leading, 16)
            }
        }
        .listStyle(.plain)
        .listSectionSpacing(.compact)
        .contentMargins(.top, 0, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(Color.homeBackground)
        .refreshable {
            await model.bills.load()
        }
    }
}

// MARK: - Summary card

private struct SummaryCard: View {
    let title: String
    let amount: Int64
    let tint: Color
    let iconBackground: Color
    let systemImage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 20).fill(iconBackground)
                Image(systemName: systemImage)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: 48, height: 48)

            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.black)

            Text(CurrencyFormatter.rupiah(amount))
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(.white)
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .strokeBorder(Color(hex: "#D9D9DC"), lineWidth: 1)
                )
        )
    }
}

#Preview {
    NavigationStack {
        HomeScreen(
            displayName: "Guest",
            groupClient: AppEnvironment.preview.groups,
            friendshipClient: AppEnvironment.preview.friendships,
            expenseClient: AppEnvironment.preview.expenses,
            meClient: AppEnvironment.preview.me,
            receiptImporter: AppEnvironment.preview.receiptImporter
        )
    }
    .environment(AppRouter())
}
