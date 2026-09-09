import SwiftUI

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
        recentBillsList
            .navigationTitle("Hai \(model.displayName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Tambah bill baru", systemImage: "plus") {
                        showsNewBillFlow = true
                    }
                }
            }
            .task {
                if model.bills.recentBills.isEmpty { await model.bills.load() }
            }

            .sheet(isPresented: $showsNewBillFlow) {
                NewBillFlowScreen(
                    groupClient: groupClient,
                    friendshipClient: friendshipClient,
                    expenseClient: expenseClient,
                    receiptImporter: receiptImporter,
                    onCreated: { expense in

                        showsNewBillFlow = false
                        Task {
                            try? await Task.sleep(for: .milliseconds(400))
                            router.navigate(to: .expense(expense.id))
                        }
                    }
                )
            }
    }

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

    private var recentBillsList: some View {
        List {
            Section {
                VStack(spacing: 14) {
                    summaryCards
                    if !model.bills.incomingBills.isEmpty {
                        incomingBillsSection
                    }
                    filterSegments
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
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
