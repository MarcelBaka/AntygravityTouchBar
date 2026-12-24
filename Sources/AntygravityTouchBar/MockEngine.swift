import Foundation
import AgyBarCore

final class MockEngine {
    var onChange: ((BarModel) -> Void)?

    private var timer: DispatchSourceTimer?
    private var step = 0
    private var activeIndex = 0
    private var turnAnchor = Date()

    private let project1 = ProjectModel(name: "antygravity-tb", path: NSHomeDirectory(), branch: "main", changedFiles: 3)
    private let project2 = ProjectModel(name: "api-service", path: NSHomeDirectory(), branch: "feat/hooks", changedFiles: 1)

    func start() {
        stop()
        step = 0
        turnAnchor = Date()
        emitCurrent()
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + 4.5, repeating: 4.5)
        t.setEventHandler { [weak self] in
            guard let self else { return }
            self.step = (self.step + 1) % 6
            if self.step == 0 { self.turnAnchor = Date() }
            self.emitCurrent()
        }
        t.resume()
        timer = t
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    func cycleSession(_ delta: Int) {
        activeIndex = max(0, min(1, activeIndex + delta))
        emitCurrent()
    }

    func pageModel(_ index: Int) -> BarModel? {
        guard index == 0 || index == 1 else { return nil }
        return makeModel(index: index, now: Date())
    }

    private func emitCurrent() {
        onChange?(makeModel(index: activeIndex, now: Date()))
    }

    private func makeModel(index: Int, now: Date) -> BarModel {
        let pages = [
            SessionPage(rootConversationId: "demo-1", phase: step == 3 ? .waiting : (step == 4 ? .completed : (step == 5 ? .error : .working))),
            SessionPage(rootConversationId: "demo-2", phase: .completed),
        ]
        if index == 1 {
            return BarModel(
                phase: .completed,
                lastTurnDuration: 48,
                toolCount: 4,
                activeSubagents: 0,
                project: project2,
                conversationId: "demo-2",
                rootConversationId: "demo-2",
                sessionCount: 2,
                source: .demo,
                topic: "Auth refactor",
                modelName: "Gemini Helium",
                tokens: TokenSnapshot(inputTokens: 14_200, outputTokens: 1_800),
                pages: pages,
                pageIndex: 1,
                waitingElsewhereCount: step == 3 ? 1 : 0
            )
        }

        let phase: Phase
        let activity: Activity?
        let detail: String?
        let message: String?
        var turnStart: Date? = turnAnchor
        var lastDur: TimeInterval?

        switch step {
        case 0:
            phase = .working; activity = .thinking; detail = nil; message = nil
        case 1:
            phase = .working; activity = .editing; detail = "BarView.swift"; message = nil
        case 2:
            phase = .working; activity = .runningTests; detail = "swift test"; message = nil
        case 3:
            phase = .waiting; activity = nil; detail = nil; message = "2 options · ask_question"
        case 4:
            phase = .completed; activity = nil; detail = nil; message = nil
            lastDur = max(now.timeIntervalSince(turnAnchor), 1)
            turnStart = nil
        default:
            phase = .error; activity = nil; detail = nil; message = "Max invocations"; turnStart = nil
        }

        return BarModel(
            phase: phase,
            activity: activity,
            detail: detail,
            message: message,
            phaseSince: now,
            turnStartedAt: turnStart,
            lastTurnDuration: lastDur,
            toolCount: 7,
            activeSubagents: phase == .working ? 2 : 0,
            project: project1,
            conversationId: "demo-1",
            rootConversationId: "demo-1",
            sessionCount: 2,
            source: .demo,
            topic: "Touch Bar plan",
            modelName: "Gemini Helium",
            tokens: TokenSnapshot(inputTokens: 14_200, outputTokens: 1_800),
            pages: pages,
            pageIndex: 0,
            waitingElsewhereCount: 0
        )
    }
}
