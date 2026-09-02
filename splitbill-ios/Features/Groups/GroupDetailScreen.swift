import SwiftUI

struct GroupDetailScreen: View {
    @State private var model: GroupDetailViewModel
    @State private var memberSheet: MemberSheet?
    @State private var showsExpense = false
    @Environment(AppRouter.self) private var router
    private let expenseClient: any ExpenseClient
    private let receiptImporter: any ReceiptImporter

    enum MemberSheet: Identifiable {
        case friend
        case guest
        var id: Self { self }
    }

    init(
        groupID: UUID,
        groupClient: any GroupClient,
        expenseClient: any ExpenseClient,
        receiptImporter: any ReceiptImporter
    ) {
        _model = State(initialValue: .init(groupID: groupID, client: groupClient, expenseClient: expenseClient))
        self.expenseClient = expenseClient
        self.receiptImporter = receiptImporter
    }

    var body: some View {
        List {
            if let error = model.errorMessage {
                Text(error).foregroundStyle(.red)
            }
            if let group = model.group {
                Section("Expense") {
                    if model.expenses.isEmpty {
                        Text("Belum ada expense").foregroundStyle(.secondary)
                    }
                    ForEach(model.expenses) { expense in
                        Button {
                            router.navigate(to: .expense(expense.id))
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(expense.title).font(.headline)
                                    Spacer()
                                    Text(IDRFormatter.string(from: expense.declaredTotal))
                                }
                                Text(expense.status == .final ? "Final" : "Menunggu claim")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                Section("Anggota") {
                    ForEach(group.members) { member in
                        HStack {
                            Image(systemName: member.kind == "guest" ? "person.crop.circle.badge.questionmark" : "person.crop.circle")
                            VStack(alignment: .leading) {
                                Text(member.displayName)
                                Text(member.kind == "guest" ? "Guest" : member.role.rawValue.capitalized)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section {
                    Button("Tambah friend", systemImage: "person.badge.plus") { memberSheet = .friend }
                    Button("Tambah guest", systemImage: "person.crop.circle.badge.plus") { memberSheet = .guest }
                }
            }
        }
        .overlay { if model.isLoading { ProgressView() } }
        .navigationTitle(model.group?.name ?? "Grup")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Expense", systemImage: "plus.circle") { showsExpense = true }
                    .disabled(model.group == nil)
            }
        }
        .task { if model.group == nil { await model.load() } }
        .refreshable { await model.load() }
        .sheet(item: $memberSheet) { sheet in memberForm(sheet) }
        .sheet(isPresented: $showsExpense) {
            if let group = model.group {
                ManualExpenseScreen(group: group, client: expenseClient, receiptImporter: receiptImporter) { expense in
                    showsExpense = false
                    router.navigate(to: .expense(expense.id))
                }
            }
        }
    }

    private func memberForm(_ sheet: MemberSheet) -> some View {
        @Bindable var model = model
        return NavigationStack {
            Form {
                switch sheet {
                case .friend:
                    TextField("Email friend", text: $model.friendEmail)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                case .guest:
                    TextField("Nama guest", text: $model.guestName)
                }
                if let error = model.errorMessage { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle(sheet == .friend ? "Tambah Friend" : "Tambah Guest")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { memberSheet = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tambah") {
                        Task {
                            let success = switch sheet {
                            case .friend: await model.addFriend()
                            case .guest: await model.addGuest()
                            }
                            if success { memberSheet = nil }
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
