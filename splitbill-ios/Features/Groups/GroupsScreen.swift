import SwiftUI

struct GroupsScreen: View {
    @State private var model: GroupsViewModel
    @State private var showsCreateGroup = false
    /// Grup yang mau di-swipe-hapus SEDANG dikonfirmasi lewat alert — hanya
    /// dipakai untuk kasus admin (leave = hapus grup total, jadi butuh
    /// konfirmasi ekstra sebelum benar-benar terjadi).
    @State private var groupPendingDeleteConfirmation: GroupSummary?
    @Environment(AppRouter.self) private var router
    let onSignOut: @MainActor () async -> Void

    init(client: any GroupClient, onSignOut: @escaping @MainActor () async -> Void) {
        _model = State(initialValue: .init(client: client))
        self.onSignOut = onSignOut
    }

    var body: some View {
        List {
            if let error = model.errorMessage {
                Text(error).foregroundStyle(.red)
            }
            ForEach(model.groups) { group in
                Button {
                    router.navigate(to: .group(group.id))
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(group.name).font(.headline)
                        Text(group.role == .admin ? "Admin" : "Member")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button("Hapus", systemImage: "trash", role: .destructive) {
                        if group.role == .admin {
                            groupPendingDeleteConfirmation = group
                        } else {
                            Task { await model.leave(group) }
                        }
                    }
                }
            }
        }
        .alert(
            "Hapus grup ini?",
            isPresented: Binding(
                get: { groupPendingDeleteConfirmation != nil },
                set: { if !$0 { groupPendingDeleteConfirmation = nil } }
            ),
            presenting: groupPendingDeleteConfirmation
        ) { group in
            Button("Hapus", role: .destructive) {
                Task { await model.leave(group) }
            }
            Button("Batal", role: .cancel) {}
        } message: { group in
            Text("Kamu admin grup \"\(group.name)\". Menghapusnya akan menghapus grup ini untuk SEMUA anggota, bukan cuma kamu.")
        }
        .overlay {
            if model.isLoading && model.groups.isEmpty { ProgressView() }
            if !model.isLoading && model.groups.isEmpty {
                ContentUnavailableView("Belum ada grup", systemImage: "person.3", description: Text("Buat grup untuk mulai mencatat split bill."))
            }
        }
        .navigationTitle("Grup")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Button("Friend", systemImage: "person.2") { router.navigate(to: .friends) }
                    Button("Keluar", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        Task { await onSignOut() }
                    }
                } label: {
                    Label("Akun", systemImage: "person.crop.circle")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Grup Baru", systemImage: "plus") { showsCreateGroup = true }
            }
        }
        .refreshable { await model.load() }
        .task { if model.groups.isEmpty { await model.load() } }
        .sheet(isPresented: $showsCreateGroup) {
            createGroupSheet
        }
    }

    private var createGroupSheet: some View {
        @Bindable var model = model
        return NavigationStack {
            Form {
                TextField("Nama grup", text: $model.newGroupName)
                if let error = model.errorMessage { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Grup Baru")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { showsCreateGroup = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan") {
                        Task { if await model.createGroup() { showsCreateGroup = false } }
                    }
                    .disabled(model.newGroupName.trimmingCharacters(in: .whitespacesAndNewlines).count < 2)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
