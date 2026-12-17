import Foundation
import Testing
@testable import DailyLog

@Suite("Capability gating")
struct CapabilityGatingTests {
    private let fullAPI = DestinationCapabilities.full
    private let webhookWriteOnly: DestinationCapabilities = [.listTasks, .listProjects]
    private let localFile: DestinationCapabilities = [
        .listTasks, .editTasks, .deleteTasks, .listProjects, .createProjects, .pinProjects,
    ]

    @Test("TaskActionAvailability exposes every action for the full API")
    func taskActionsFullAPI() {
        let actions = TaskActionAvailability(capabilities: fullAPI)
        #expect(actions.canToggle)
        #expect(actions.canRename)
        #expect(actions.canDelete)
        #expect(actions.canPin)
        #expect(actions.canCreateProject)
        #expect(actions.canEdit)
        #expect(actions.hasTaskActions)
    }

    @Test("TaskActionAvailability hides write actions for a write-only webhook")
    func taskActionsWebhook() {
        let actions = TaskActionAvailability(capabilities: webhookWriteOnly)
        #expect(!actions.canToggle)
        #expect(!actions.canRename)
        #expect(!actions.canDelete)
        #expect(!actions.canPin)
        #expect(!actions.canCreateProject)
        #expect(!actions.canEdit)
        #expect(!actions.hasTaskActions)
    }

    @Test("TaskActionAvailability supports edit, delete, create and pin for local files without identity")
    func taskActionsLocalFile() {
        let actions = TaskActionAvailability(capabilities: localFile)
        #expect(actions.canToggle)
        #expect(actions.canRename)
        #expect(actions.canDelete)
        #expect(actions.canPin)
        #expect(actions.canCreateProject)
        #expect(actions.canEdit)
        #expect(actions.hasTaskActions)
        #expect(!localFile.contains(.identity))
    }

    @Test("TaskActionAvailability disables everything without capabilities")
    func taskActionsEmpty() {
        let actions = TaskActionAvailability(capabilities: [])
        #expect(!actions.canToggle)
        #expect(!actions.canRename)
        #expect(!actions.canDelete)
        #expect(!actions.canPin)
        #expect(!actions.canCreateProject)
        #expect(!actions.hasTaskActions)
    }

    @Test("DraftSendGate blocks new-project drafts when the destination cannot create projects")
    func draftSendGateBlocksNewProjects() {
        let existing = Draft(task: "Ship release", projectID: "p1", newProjectName: nil, status: .notStarted)
        let newProject = Draft(task: "Write notes", projectID: nil, newProjectName: "General", status: .notStarted)

        let blocked = DraftSendGate(drafts: [existing, newProject], canCreateProjects: false)
        #expect(blocked.includedCount == 2)
        #expect(blocked.missingProjectCount == 0)
        #expect(blocked.newProjectCount == 1)
        #expect(blocked.needsNewProjectBlock)
        #expect(blocked.hasBlockingIssue)
        #expect(!blocked.canSend)
        #expect(blocked.newProjectBlockMessage?.contains("can't create projects") == true)

        let allowed = DraftSendGate(drafts: [existing, newProject], canCreateProjects: true)
        #expect(allowed.canSend)
        #expect(!allowed.needsNewProjectBlock)
        #expect(allowed.newProjectBlockMessage == nil)
    }

    @Test("DraftSendGate still blocks missing projects and ignores excluded drafts")
    func draftSendGateMissingAndExcluded() {
        let existing = Draft(task: "Ship release", projectID: "p1", newProjectName: nil, status: .notStarted)
        let missing = Draft(task: "Needs assignment", projectID: nil, newProjectName: nil, status: .notStarted)
        let excludedNew = Draft(task: "Skip", projectID: nil, newProjectName: "Later", status: .notStarted, include: false)

        let gate = DraftSendGate(drafts: [existing, missing, excludedNew], canCreateProjects: false)
        #expect(gate.includedCount == 2)
        #expect(gate.missingProjectCount == 1)
        #expect(gate.newProjectCount == 0)
        #expect(!gate.needsNewProjectBlock)
        #expect(gate.newProjectBlockMessage == nil)
        #expect(!gate.canSend)

        let noneIncluded = DraftSendGate(drafts: [excludedNew], canCreateProjects: true)
        #expect(noneIncluded.includedCount == 0)
        #expect(!noneIncluded.canSend)
    }

    @Test("IdentityLabel uses user details only when the destination has identity")
    func identityLabelUsesIdentityOnlyWhenAvailable() {
        let user = User(id: "u1", email: "sam@example.com", name: "  Sam  ", role: "admin")

        #expect(IdentityLabel.title(user: user, profileName: "Work", capabilities: fullAPI) == "Sam")
        #expect(IdentityLabel.title(user: user, profileName: "Work", capabilities: webhookWriteOnly) == "Work")
        #expect(IdentityLabel.title(user: user, profileName: "Local Notes", capabilities: localFile) == "Local Notes")
    }

    @Test("IdentityLabel falls back through email, profile name and disconnected state")
    func identityLabelFallbacks() {
        let emailOnly = User(id: "u2", email: "  sam@example.com ", name: "   ", role: nil)

        #expect(IdentityLabel.title(user: emailOnly, profileName: "Work", capabilities: fullAPI) == "sam@example.com")
        #expect(IdentityLabel.title(user: nil, profileName: "  Work  ", capabilities: fullAPI) == "Work")
        #expect(IdentityLabel.title(user: nil, profileName: "  Hooks ", capabilities: webhookWriteOnly) == "Hooks")
        #expect(IdentityLabel.title(user: nil, profileName: nil, capabilities: fullAPI) == "Not connected")
    }
}
