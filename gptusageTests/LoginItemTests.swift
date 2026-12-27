import Foundation
import ServiceManagement
import Testing
@testable import gptusage

private actor TestLoginItem: LoginItemService {
    enum Failure: Error { case denied }
    private var current: SMAppService.Status
    private let requiresApproval: Bool
    private let fails: Bool
    private(set) var changes: [Bool] = []

    init(_ initial: SMAppService.Status = .notRegistered, requiresApproval: Bool = false, fails: Bool = false) {
        current = initial
        self.requiresApproval = requiresApproval
        self.fails = fails
    }

    func status() -> SMAppService.Status { current }
    func updateFromSystem(_ status: SMAppService.Status) { current = status }

    func register() throws {
        changes.append(true)
        if fails { throw Failure.denied }
        current = requiresApproval ? .requiresApproval : .enabled
    }

    func unregister() throws {
        changes.append(false)
        if fails { throw Failure.denied }
        current = .notRegistered
    }
}

@MainActor
struct LoginItemTests {
    @Test func openingSettingsAndRefreshingNeverRegisters() async {
        let service = TestLoginItem()
        let login = LoginItemController(service: service)
        await login.refresh()
        #expect(!login.isEnabled && login.canToggle)
        await service.updateFromSystem(.enabled)
        await login.refresh()
        #expect(login.isEnabled)
        await service.updateFromSystem(.notRegistered)
        await login.refresh()
        #expect(!login.isEnabled)
        #expect(await service.changes.isEmpty)
    }

    @Test func changesAreIdempotentAndSurviveReopening() async {
        let service = TestLoginItem()
        let login = LoginItemController(service: service)
        await login.refresh()
        await login.setEnabled(true)
        await login.setEnabled(true)
        let reopened = LoginItemController(service: service)
        await reopened.refresh()
        #expect(reopened.isEnabled)
        await reopened.setEnabled(false)
        await reopened.setEnabled(false)
        #expect(!reopened.isEnabled && reopened.canToggle)
        #expect(reopened.issue == nil)
        #expect(await service.changes == [true, false])
    }

    @Test func pendingApprovalIsNotReportedAsEnabledAndCanBeWithdrawn() async {
        let service = TestLoginItem(requiresApproval: true)
        let login = LoginItemController(service: service)
        await login.setEnabled(true)
        #expect(login.issue == .approvalRequired)
        #expect(!login.isEnabled && !login.canToggle)
        await login.setEnabled(true)
        await login.setEnabled(false)
        #expect(login.status == .notRegistered)
        #expect(login.issue == nil)
        #expect(await service.changes == [true, false])
    }

    @Test func systemDenialIsRespectedEvenIfTheSwitchWasStale() async {
        let service = TestLoginItem()
        let login = LoginItemController(service: service)
        await login.refresh()
        await service.updateFromSystem(.requiresApproval)
        await login.setEnabled(true)
        #expect(login.issue == .approvalRequired)
        await service.updateFromSystem(.enabled)
        await login.refresh()
        #expect(login.isEnabled && login.issue == nil)
        #expect(await service.changes.isEmpty)
    }

    @Test func failuresKeepTheSystemState() async {
        let disabled = LoginItemController(service: TestLoginItem(fails: true))
        await disabled.setEnabled(true)
        #expect(!disabled.isEnabled && disabled.issue == .enableFailed)
        let enabled = LoginItemController(service: TestLoginItem(.enabled, fails: true))
        await enabled.setEnabled(false)
        #expect(enabled.isEnabled && enabled.issue == .disableFailed)
        #expect(enabled.canToggle && !enabled.isChanging)
    }

    @Test func firstRegistrationCanCreateAMissingSystemRecord() async {
        let service = TestLoginItem(.notFound)
        let missing = LoginItemController(service: service)
        await missing.refresh()
        #expect(!missing.isEnabled && missing.canToggle)
        #expect(await service.changes.isEmpty)
        await missing.setEnabled(true)
        #expect(missing.isEnabled && missing.issue == nil)
        #expect(await service.changes == [true])
    }

    @Test func translocatedAppsCannotRegister() async {
        let service = TestLoginItem()
        let temporary = URL(filePath: "/private/var/AppTranslocation/Transient/GPT Usage.app")
        let translocated = LoginItemController(service: service, appURL: temporary)
        await translocated.refresh()
        await translocated.setEnabled(true)
        #expect(!translocated.canToggle && translocated.issue == .temporaryLocation)
        #expect(await service.changes.isEmpty)
    }
}
