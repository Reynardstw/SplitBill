import SwiftUI

struct GroupDetailScreen: View {
    @State private var model: GroupDetailViewModel
    @State private var memberSheet: MemberSheet?
    @State private var showsExpense = false
    @State private var selectedMember: GroupParticipant?
    @State private var pendingRemoval: GroupParticipant?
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
        currentUserID: UUID?,
        groupClient: any GroupClient,
        expenseClient: any ExpenseClient,
        friendshipClient: any FriendshipClient,
        receiptImporter: any ReceiptImporter
    ) {
        _model = State(initialValue: .init(
            groupID: groupID,
            currentUserID: currentUserID,
            client: groupClient,
            expenseClient: expenseClient,
            friendshipClient: friendshipClient
        ))
        self.expenseClient = expenseClient
        self.receiptImporter = receiptImporter
    }

    private let avatarColumns = [GridItem(.adaptive(minimum: 72, maximum: 88), spacing: 16)]

    var body: some View {
        List {
            if let error = model.errorMessage {
                Text(error).foregroundStyle(.red)
            }
            if let group = model.group {
                Section("Bills") {
                    if model.expenses.isEmpty {
                        Text("No bills yet").foregroundStyle(.secondary)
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
                                Text(expense.status == .final ? "Final" : "Awaiting claims")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                Section("Members") {
                    LazyVGrid(columns: avatarColumns, spacing: 16) {
                        ForEach(group.members) { member in
                            memberAvatar(member)
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section {
                    Button("Add Friend", systemImage: "plus") {
                        memberSheet = .friend
                        Task { await model.loadFriendshipsIfNeeded() }
                    }
                    Button("Add Guest", systemImage: "person.crop.circle.badge.plus") { memberSheet = .guest }
                }
            }
        }
        .overlay { if model.isLoading { ProgressView() } }
        .navigationTitle(model.group?.name ?? "Group")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Expense", systemImage: "plus") { showsExpense = true }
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
        .sheet(item: $selectedMember) { member in memberDetailSheet(member) }
        .confirmationDialog(
            "Cancel invitation for \(pendingRemoval?.displayName ?? "")?",
            isPresented: .init(
                get: { pendingRemoval != nil },
                set: { if !$0 { pendingRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Cancel Invitation", role: .destructive) {
                if let membershipID = pendingRemoval?.membershipID {
                    Task { await model.removeMember(membershipID: membershipID) }
                }
                pendingRemoval = nil
            }
            Button("Cancel", role: .cancel) { pendingRemoval = nil }
        }
    }

    private func memberDetailSheet(_ member: GroupParticipant) -> some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Image(systemName: member.kind == "guest" ? "person.crop.circle.badge.questionmark" : "person.crop.circle.fill")
                            .font(.system(size: 40))
                        VStack(alignment: .leading) {
                            Text(member.displayName).font(.headline)
                            if let email = member.user?.email {
                                Text(email).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Text(captionText(for: member)).foregroundStyle(.secondary)
                }
                if model.isCurrentUserAdmin, model.currentUserID != member.user?.id {
                    Section {
                        Button("Remove From Group", role: .destructive) {
                            guard let membershipID = member.membershipID else { return }
                            selectedMember = nil
                            Task { await model.removeMember(membershipID: membershipID) }
                        }
                    }
                }
            }
            .navigationTitle("Member Detail")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { selectedMember = nil }
                }
            }
        }
        .presentationDetents([.medium])
    }

    @ViewBuilder
    private func memberAvatar(_ member: GroupParticipant) -> some View {
        VStack(spacing: 4) {
            ZStack(alignment: .topLeading) {
                Image(systemName: member.kind == "guest" ? "person.crop.circle.badge.questionmark" : "person.crop.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(member.status == .pending ? .secondary : .primary)
                if model.isCurrentUserAdmin, member.status == .pending {
                    Button {
                        pendingRemoval = member
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(.white, .red)
                            .background(Circle().fill(.white))
                    }
                    .buttonStyle(.plain)
                    .offset(x: -6, y: -6)
                }
            }
            Text(member.displayName)
                .font(.caption)
                .lineLimit(1)
            Text(captionText(for: member))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard model.isCurrentUserAdmin, member.status == .accepted else { return }
            selectedMember = member
        }
    }

    private func captionText(for member: GroupParticipant) -> String {
        if member.status == .pending { return "Pending" }
        return member.kind == "guest" ? "Guest" : member.role.rawValue.capitalized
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
                        TextField("New friend's email", text: $model.friendEmail)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                        Button("Add") {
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
            .navigationTitle("Add Friend")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { memberSheet = nil }
                }
            }
        }
    }

    private var addGuestForm: some View {
        @Bindable var model = model
        return NavigationStack {
            Form {
                TextField("Guest name", text: $model.guestName)
                if let error = model.errorMessage { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Add Guest")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { memberSheet = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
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
