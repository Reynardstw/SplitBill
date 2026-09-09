import Foundation
import Observation

@MainActor
@Observable
final class HomeViewModel {
    private(set) var displayName: String

    let bills: RecentBillsViewModel

    let groupPicker: GroupPickerViewModel

    init(displayName: String, groupClient: any GroupClient, meClient: any MeClient) {
        self.displayName = displayName
        self.bills = RecentBillsViewModel(meClient: meClient)
        self.groupPicker = GroupPickerViewModel(groupClient: groupClient)
    }
}
