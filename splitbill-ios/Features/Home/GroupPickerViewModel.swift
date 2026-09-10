import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class GroupPickerViewModel {
    private(set) var groupsForPicker: [GroupSummary] = []
    private(set) var isLoadingGroups = false
    private(set) var isLoadingSelectedGroup = false
    var pickerErrorMessage: String?

    private let groupClient: any GroupClient

    init(groupClient: any GroupClient) {
        self.groupClient = groupClient
    }

    func loadGroupsForPicker() async {
        isLoadingGroups = true
        pickerErrorMessage = nil
        defer { isLoadingGroups = false }
        do {
            groupsForPicker = try await groupClient.groups()
        } catch {
            pickerErrorMessage = error.localizedDescription
        }
    }

    func loadGroupDetail(id: UUID) async -> GroupDetail? {
        isLoadingSelectedGroup = true
        pickerErrorMessage = nil
        defer { isLoadingSelectedGroup = false }
        do {
            return try await groupClient.group(id: id)
        } catch {
            pickerErrorMessage = error.localizedDescription
            return nil
        }
    }
}

struct GroupPickerSheet: View {
    let model: GroupPickerViewModel
    let onSelect: @MainActor (GroupDetail) -> Void

    var onCancel: (@MainActor () -> Void)?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let error = model.pickerErrorMessage {
                    Text(error).foregroundStyle(.red)
                }
                ForEach(model.groupsForPicker) { group in
                    Button {
                        Task {
                            if let detail = await model.loadGroupDetail(id: group.id) {
                                onSelect(detail)
                            }
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(group.name).font(.headline)
                                Text(group.role == .admin ? "Admin" : "Member")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if model.isLoadingSelectedGroup {
                                ProgressView()
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(model.isLoadingSelectedGroup)
                }
            }
            .overlay {
                if model.isLoadingGroups && model.groupsForPicker.isEmpty {
                    ProgressView()
                }
                if !model.isLoadingGroups && model.groupsForPicker.isEmpty {
                    ContentUnavailableView(
                        "No groups yet",
                        systemImage: "person.3",
                        description: Text("Create a group in the Groups tab before adding a bill.")
                    )
                }
            }
            .navigationTitle("Choose Group")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if let onCancel { onCancel() } else { dismiss() }
                    }
                }
            }
        }

    }
}
