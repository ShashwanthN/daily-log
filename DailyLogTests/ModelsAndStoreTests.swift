import Foundation
import Testing
@testable import DailyLog

@Suite("Models and DigestWatermarkStore", .serialized)
struct ModelsAndStoreTests {
    @Test("Draft defaults to included with optional project assignment")
    func draftDefaults() {
        let draft = Draft(task: "Write tests", projectID: nil, newProjectName: nil, status: .inProgress)
        #expect(draft.include)
        #expect(draft.projectID == nil)
        #expect(draft.newProjectName == nil)
        #expect(draft.status == .inProgress)
    }

    @Test("ProjectContext.build summarizes today status and recent tasks")
    func projectContextBuild() {
        let projects = [
            Project(id: "p1", name: "Alpha", pinned: nil),
            Project(id: "p2", name: "Beta", pinned: nil),
        ]
        let todayTasks = [
            LogTask(id: "t1", projectId: "p1", projectName: "Alpha", date: "2026-12-16", task: "Write tests", reference: nil, comments: nil, status: "Completed", startTime: nil, endTime: nil),
            LogTask(id: "t2", projectId: "p1", projectName: "Alpha", date: "2026-12-16", task: "Fix bug", reference: nil, comments: nil, status: "In Progress", startTime: nil, endTime: nil),
            LogTask(id: "t3", projectId: "p1", projectName: "Alpha", date: "2026-12-16", task: "Review PR", reference: nil, comments: nil, status: "Completed", startTime: nil, endTime: nil),
        ]
        let recentTasks = [
            LogTask(id: "r1", projectId: "p1", projectName: "Alpha", date: "2026-12-15", task: "write tests", reference: nil, comments: nil, status: "Completed", startTime: nil, endTime: nil),
            LogTask(id: "r2", projectId: "p1", projectName: "Alpha", date: "2026-12-15", task: "Refactor API", reference: nil, comments: nil, status: "Completed", startTime: nil, endTime: nil),
        ]

        let contexts = ProjectContext.build(projects: projects, todayTasks: todayTasks, recentTasks: recentTasks)
        let alpha = contexts.first { $0.project.id == "p1" }
        let beta = contexts.first { $0.project.id == "p2" }

        #expect(contexts.count == 2)
        #expect(alpha?.todayStatusSummary == "1 In Progress, 2 Completed")
        #expect(alpha?.recentTasks == [
            "[Completed] Write tests",
            "[In Progress] Fix bug",
            "[Completed] Review PR",
            "[Completed] Refactor API",
        ])
        #expect(alpha?.promptLine.contains("Alpha") == true)
        #expect(alpha?.promptLine.contains("today: 1 In Progress, 2 Completed") == true)
        #expect(beta?.todayStatusSummary == "none yet")
        #expect(beta?.recentTasks.isEmpty == true)
    }

    @Test("DigestWatermarkStore marks, reads, and clears watermarks for an isolated day")
    func digestWatermarkStoreLifecycle() {
        let defaults = UserDefaults.standard
        let storageKey = "digestSessionWatermarks"
        let day = "1999-01-01"
        let original = defaults.object(forKey: storageKey)
        defer {
            if let original {
                defaults.set(original, forKey: storageKey)
            } else {
                defaults.removeObject(forKey: storageKey)
            }
        }

        DigestWatermarkStore.clear(for: day)
        #expect(DigestWatermarkStore.watermarks(for: day).isEmpty)

        let firstDate = Date(timeIntervalSince1970: 1_700_000_000)
        let laterDate = Date(timeIntervalSince1970: 1_700_000_500)
        let included = WorkSession(
            id: "session-1",
            source: .claudeCode,
            title: "Session 1",
            projectName: "Project",
            workspacePath: "/tmp/project",
            lastActivity: firstDate,
            prompts: [],
            outcomeSnippet: nil,
            include: true
        )
        let excluded = WorkSession(
            id: "session-2",
            source: .openCode,
            title: "Session 2",
            projectName: "Project",
            workspacePath: "/tmp/project",
            lastActivity: firstDate,
            prompts: [],
            outcomeSnippet: nil,
            include: false
        )

        DigestWatermarkStore.markSent([included, excluded], for: day)
        let marked = DigestWatermarkStore.watermarks(for: day)
        #expect(marked.count == 1)
        #expect(marked["session-2"] == nil)
        #expect(abs((marked["session-1"] ?? .distantPast).timeIntervalSince1970 - firstDate.timeIntervalSince1970) < 0.001)

        let earlierOlder = WorkSession(
            id: "session-1",
            source: .claudeCode,
            title: "Session 1",
            projectName: "Project",
            workspacePath: "/tmp/project",
            lastActivity: firstDate.addingTimeInterval(-60),
            prompts: [],
            outcomeSnippet: nil,
            include: true
        )
        DigestWatermarkStore.markSent([earlierOlder], for: day)
        let unchanged = DigestWatermarkStore.watermarks(for: day)
        #expect(abs((unchanged["session-1"] ?? .distantPast).timeIntervalSince1970 - firstDate.timeIntervalSince1970) < 0.001)

        let newer = WorkSession(
            id: "session-1",
            source: .claudeCode,
            title: "Session 1",
            projectName: "Project",
            workspacePath: "/tmp/project",
            lastActivity: laterDate,
            prompts: [],
            outcomeSnippet: nil,
            include: true
        )
        DigestWatermarkStore.markSent([newer], for: day)
        let advanced = DigestWatermarkStore.watermarks(for: day)
        #expect(abs((advanced["session-1"] ?? .distantPast).timeIntervalSince1970 - laterDate.timeIntervalSince1970) < 0.001)

        DigestWatermarkStore.clear(for: day)
        #expect(DigestWatermarkStore.watermarks(for: day).isEmpty)
    }

    @Test("Organizer.isDuplicateTask catches exact and reworded same-project duplicates while keeping distinct tasks")
    func organizerDuplicateDetection() {
        let projects = [
            Project(id: "p1", name: "Daily Log", pinned: nil),
            Project(id: "p2", name: "Mobile App", pinned: nil),
        ]
        let existing = [
            LogTask(
                id: "t1",
                projectId: "p1",
                projectName: "Daily Log",
                date: "2026-12-17",
                task: "Implement Bearer token /whoami identity support in APIClient",
                reference: nil,
                comments: nil,
                status: "Completed",
                startTime: nil,
                endTime: nil
            ),
            LogTask(
                id: "t2",
                projectId: "p1",
                projectName: "Daily Log",
                date: "2026-12-17",
                task: "Redesign Settings window in Gallery Checklist style",
                reference: nil,
                comments: nil,
                status: "Completed",
                startTime: nil,
                endTime: nil
            ),
        ]
        let draftsSoFar = [
            Draft(task: "Add unit tests for DigestWatermarkStore lifecycle", projectID: "p1", newProjectName: nil, status: .completed),
        ]

        // Exact normalized duplicate
        #expect(Organizer.isDuplicateTask(
            "implement bearer token whoami identity support in apiclient",
            projectID: "p1",
            projects: projects,
            existingTasks: existing,
            draftsSoFar: draftsSoFar
        ))

        // Slightly reworded / inflected paraphrase on the same project
        #expect(Organizer.isDuplicateTask(
            "Implemented Bearer token /whoami identity support for APIClient",
            projectID: "p1",
            projects: projects,
            existingTasks: existing,
            draftsSoFar: draftsSoFar
        ))
        #expect(Organizer.isDuplicateTask(
            "Redesigned Gallery Checklist Settings window UI",
            projectID: "p1",
            projects: projects,
            existingTasks: existing,
            draftsSoFar: draftsSoFar
        ))

        // Duplicate against draftsSoFar from earlier batch
        #expect(Organizer.isDuplicateTask(
            "Added DigestWatermarkStore lifecycle unit tests",
            projectID: "p1",
            projects: projects,
            existingTasks: existing,
            draftsSoFar: draftsSoFar
        ))

        // Distinct new work on the same project must NOT be dropped
        #expect(!Organizer.isDuplicateTask(
            "Deduplicate digest pulls against already logged tasks",
            projectID: "p1",
            projects: projects,
            existingTasks: existing,
            draftsSoFar: draftsSoFar
        ))

        // Different project with overlapping words must NOT be dropped as fuzzy duplicate
        #expect(!Organizer.isDuplicateTask(
            "Redesign Settings screen in Gallery Checklist style",
            projectID: "p2",
            projects: projects,
            existingTasks: existing,
            draftsSoFar: draftsSoFar
        ))
    }

    @Test("Organizer.filterDuplicates prunes cached drafts that now match logged tasks")
    func organizerFilterDuplicates() {
        let projects = [Project(id: "p1", name: "Daily Log", pinned: nil)]
        let existing = [
            LogTask(
                id: "t1",
                projectId: "p1",
                projectName: "Daily Log",
                date: "2026-12-17",
                task: "Fix Gallery Checklist contrast tokens in Components",
                reference: nil,
                comments: nil,
                status: "Completed",
                startTime: nil,
                endTime: nil
            ),
        ]
        let cachedDrafts = [
            Draft(task: "Fixed Gallery Checklist contrast tokens in Components", projectID: "p1", newProjectName: nil, status: .completed),
            Draft(task: "Package release DMG artifacts and sha256 checksums", projectID: "p1", newProjectName: nil, status: .completed),
            Draft(task: "Package release DMG artifacts with sha256 checksums", projectID: "p1", newProjectName: nil, status: .completed),
        ]

        let filtered = Organizer.filterDuplicates(cachedDrafts, existingTasks: existing, projects: projects)
        #expect(filtered.count == 1)
        #expect(filtered.first?.task == "Package release DMG artifacts and sha256 checksums")
    }
}
