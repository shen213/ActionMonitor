import ServiceManagement
import SwiftUI

@MainActor
final class LoginItemModel: ObservableObject {
    @Published private(set) var status: SMAppService.Status = .notRegistered
    @Published private(set) var errorCode: Int?
    let isAppBundle = Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil

    var registered: Bool { status == .enabled || status == .requiresApproval }

    func refresh() {
        if isAppBundle { status = SMAppService.mainApp.status }
    }

    func setEnabled(_ enabled: Bool) {
        guard isAppBundle else { return }
        errorCode = nil
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            errorCode = (error as NSError).code
        }
        refresh()
    }

    func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}
