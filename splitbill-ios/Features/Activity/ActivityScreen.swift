import SwiftUI

/// Tab Activity — isinya sama persis dengan "Recent Bills" di Home (data
/// dari `RecentBillsViewModel`/`GET /me/recent-bills`), cuma ditampilkan
/// full-screen tanpa summary card & sudah include filter segmentnya.
/// Sengaja instance `RecentBillsViewModel` terpisah dari yang dipakai Home
/// (bukan di-share satu instance) supaya masing2 tab independen soal kapan
/// nge-load/refresh.
///
/// Sengaja TIDAK dibungkus `NavigationStack` sendiri — sama seperti Home &
/// Groups (lihat catatan di `RootView.MainTabView`), supaya `router.navigate`
/// ke `.expense(...)` tetap lewat satu NavigationStack yang sama di RootView.
struct ActivityScreen: View {
    @State private var model: RecentBillsViewModel
    @Environment(AppRouter.self) private var router

    init(meClient: any MeClient) {
        _model = State(initialValue: .init(meClient: meClient))
    }

    var body: some View {
        VStack(spacing: 14) {
            filterSegments
                .padding(.horizontal, 16)
                .padding(.top, 12)
            list
        }
        .background(Color.homeBackground)
        .navigationTitle("Activity")
        .task {
            if model.recentBills.isEmpty { await model.load() }
        }
    }

    private var filterSegments: some View {
        HStack(spacing: 4) {
            ForEach(HomeFilter.allCases, id: \.self) { filter in
                Button {
                    withAnimation(.snappy(duration: 0.2)) { model.selectedFilter = filter }
                } label: {
                    Text(filter.title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 3)
                        .background {
                            if model.selectedFilter == filter {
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

    private var list: some View {
        List {
            if model.filteredBills.isEmpty {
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
                ForEach(model.filteredBills) { bill in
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
        }
        .listStyle(.plain)
        .contentMargins(.top, 8, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(Color.homeBackground)
        .refreshable {
            await model.load()
        }
    }
}

#Preview {
    NavigationStack {
        ActivityScreen(meClient: AppEnvironment.preview.me)
    }
    .environment(AppRouter())
}
