import SwiftUI

struct FriendsScreen: View {
    @State private var model: FriendsViewModel
    @State private var showsRequest = false

    init(client: any FriendshipClient) {
        _model = State(initialValue: FriendsViewModel(client: client))
    }

    var body: some View {
        friendsList
            .refreshable { await model.load() }
            .navigationTitle("Friend")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Add Friend", systemImage: "plus") {
                        showsRequest = true
                    }
                }
            }
            .task { if model.friendships.isEmpty { await model.load() } }
            .sheet(isPresented: $showsRequest) { requestSheet }
    }

    private var friendsList: some View {
        List {
            if let error = model.errorMessage {
                Text(error).foregroundStyle(.red)
            }
            if !model.incomingRequests.isEmpty {
                Section("Incoming Friend Request") {
                    ForEach(model.incomingRequests) { friendship in
                        incomingRequestRow(friendship)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button("Delete", systemImage: "trash", role: .destructive) {
                                    Task { await model.remove(friendship) }
                                }
                            }
                    }
                }
            }
            Section("Friend List") {
                ForEach(model.acceptedFriendships) { friendship in
                    friendRow(friendship)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                Task { await model.remove(friendship) }
                            }
                        }
                }
            }
        }
        .overlay {
            if model.isLoading { ProgressView() }
            if !model.isLoading && model.friendships.isEmpty {
                ContentUnavailableView("No friends yet", systemImage: "person.2", description: Text("Send a request using their email."))
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.homeBackground)
    }

    private func friendRow(_ friendship: Friendship) -> some View {
        Text(friendship.user.displayName).font(.headline)
    }

    private func incomingRequestRow(_ friendship: Friendship) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(friendship.user.displayName).font(.headline)
                Text(friendship.user.email).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                Task { await model.reject(friendship) }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.red)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.isMutating)

            Button {
                Task { await model.accept(friendship) }
            } label: {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.green)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.isMutating)
        }
    }

    private var requestSheet: some View {
        @Bindable var model = model
        return NavigationStack {
            Form {
                TextField("Email", text: $model.email)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if let error = model.errorMessage { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Add Friend")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showsRequest = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") { Task { if await model.sendRequest() { showsRequest = false } } }
                        .disabled(model.isMutating)
                }
            }
        }
    }
}
