import SwiftUI

struct FriendsScreen: View {
    @State private var model: FriendsViewModel
    @State private var showsRequest = false

    init(client: any FriendshipClient) {
        _model = State(initialValue: FriendsViewModel(client: client))
    }

    var body: some View {
        List {
            if let error = model.errorMessage {
                Text(error).foregroundStyle(.red)
            }
            if !model.incomingRequests.isEmpty {
                Section("Permintaan masuk") {
                    ForEach(model.incomingRequests) { friendship in
                        friendRow(friendship, incoming: true)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button("Hapus", systemImage: "trash", role: .destructive) {
                                    Task { await model.remove(friendship) }
                                }
                            }
                    }
                }
            }
            Section("Friend") {
                ForEach(model.otherFriendships) { friendship in
                    friendRow(friendship, incoming: false)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button("Hapus", systemImage: "trash", role: .destructive) {
                                Task { await model.remove(friendship) }
                            }
                        }
                }
            }
        }
        .overlay {
            if model.isLoading { ProgressView() }
            if !model.isLoading && model.friendships.isEmpty {
                ContentUnavailableView("Belum ada friend", systemImage: "person.2", description: Text("Kirim request berdasarkan email."))
            }
        }
        .navigationTitle("Friend")
        .toolbar {
            Button("Tambah", systemImage: "person.badge.plus") { showsRequest = true }
        }
        .task { if model.friendships.isEmpty { await model.load() } }
        .refreshable { await model.load() }
        .sheet(isPresented: $showsRequest) { requestSheet }
    }

    private func friendRow(_ friendship: Friendship, incoming: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(friendship.user.displayName).font(.headline)
            Text(friendship.user.email).font(.caption).foregroundStyle(.secondary)
            if incoming {
                HStack {
                    Button("Terima") { Task { await model.accept(friendship) } }
                        .buttonStyle(.borderedProminent)
                    Button("Tolak", role: .destructive) { Task { await model.reject(friendship) } }
                        .buttonStyle(.bordered)
                }
            } else {
                Text(statusLabel(friendship))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .disabled(model.isMutating)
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
            .navigationTitle("Tambah Friend")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Batal") { showsRequest = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kirim") { Task { if await model.sendRequest() { showsRequest = false } } }
                        .disabled(model.isMutating)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func statusLabel(_ friendship: Friendship) -> String {
        switch friendship.status {
        case .pending: friendship.direction == "outgoing" ? "Request terkirim" : "Menunggu"
        case .accepted: "Friend"
        case .rejected: "Ditolak"
        case .blocked: "Diblokir"
        }
    }
}
