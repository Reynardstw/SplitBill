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
        friendshipClient: any FriendshipClient,
        receiptImporter: any ReceiptImporter
    ) {
        _model = State(initialValue: .init(
            groupID: groupID,
            client: groupClient,
            expenseClient: expenseClient,
            friendshipClient: friendshipClient
        ))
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
                    Button("Tambah friend", systemImage: "person.badge.plus") {
                        memberSheet = .friend
                        Task { await model.loadFriendshipsIfNeeded() }
                    }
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

    @ViewBuilder
    private func memberForm(_ sheet: MemberSheet) -> some View {
        switch sheet {
        case .friend:
            addFriendContactList
        case .guest:
            addGuestForm
        }
    }

    private var addFriendContactList: some View {
        @Bindable var model = model
        return NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("Email friend baru", text: $model.friendEmail)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                        Button("Tambah") {
                            Task {
                                if await model.addFriend() { memberSheet = nil }
                            }
                        }
                        .disabled(!model.friendEmail.contains("@") || model.isAddingFriend)
                    }
                }
                if let error = model.errorMessage {
                    Text(error).foregroundStyle(.red)
                }
                if model.isLoadingFriends && model.friendships.isEmpty {
                    ProgressView()
                } else {
                    ForEach(model.friendSections, id: \.letter) { section in
                        Section(section.letter) {
                            ForEach(section.friendships) { friendship in
                                Button {
                                    Task {
                                        if await model.addFriend(email: friendship.user.email) {
                                            memberSheet = nil
                                        }
                                    }
                                } label: {
                                    HStack {
                                        Image(systemName: "person.crop.circle")
                                        Text(friendship.user.displayName)
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .disabled(model.isAddingFriend)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Tambah Friend")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { memberSheet = nil }
                }
            }
        }
    }

    private var addGuestForm: some View {
        @Bindable var model = model
        return NavigationStack {
            Form {
                TextField("Nama guest", text: $model.guestName)
                if let error = model.errorMessage { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Tambah Guest")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { memberSheet = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tambah") {
                        Task {
                            if await model.addGuest() { memberSheet = nil }
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
