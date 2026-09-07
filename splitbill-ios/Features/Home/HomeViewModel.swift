import Foundation
import Observation

@MainActor
@Observable
final class HomeViewModel {
    private(set) var displayName: String

    /// Data "Recent Bills" diekstrak ke `RecentBillsViewModel` supaya bisa
    /// dipakai ulang persis sama di Activity tab — lihat `ActivityScreen`.
    let bills: RecentBillsViewModel

    /// Logic pilih-grup diekstrak ke `GroupPickerViewModel` supaya bisa dipakai
    /// ulang dari `NewBillFlowScreen` (alur "Add Participant") tanpa menyeret
    /// properti ringkasan Home yang tidak relevan di sana.
    let groupPicker: GroupPickerViewModel

    init(displayName: String, groupClient: any GroupClient, meClient: any MeClient) {
        self.displayName = displayName
        self.bills = RecentBillsViewModel(meClient: meClient)
        self.groupPicker = GroupPickerViewModel(groupClient: groupClient)
    }
}
