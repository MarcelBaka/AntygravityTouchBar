import Foundation

public enum HookProcessor {
    public static func isInternalScratchPath(_ path: String) -> Bool {
        let lower = path.lowercased()
        return lower.contains("/.gemini/antigravity/brain/")
            || lower.contains("/.gemini/antigravity-cli/brain/")
            || lower.hasSuffix("/.gemini/antigravity/scratch")
            || lower.hasSuffix("/.gemini/antigravity-ide/scratch")
    }

    public static func apply(_ payload: [String: Any], to existing: SessionRecord?, now: Date = Date()) -> SessionRecord? {
        let event = (payload["hookEventName"] as? String) ?? ""
        guard let conversationId = (payload["conversationId"] as? String), !conversationId.isEmpty else {
            return existing
        }
        let rootId = (payload["rootConversationId"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? existing?.rootConversationId
            ?? conversationId

        let workspaces = (payload["workspacePaths"] as? [String] ?? existing?.workspacePaths ?? [])
            .filter { !$0.isEmpty && !isInternalScratchPath($0) }
        let payloadCwd = (payload["cwd"] as? String).flatMap { ($0.isEmpty || isInternalScratchPath($0)) ? nil : $0 }
        let existingCwd = existing.flatMap { ($0.cwd.isEmpty || isInternalScratchPath($0.cwd)) ? nil : $0.cwd }
        let cwd = payloadCwd ?? workspaces.first ?? existingCwd ?? ""

        var r = existing ?? SessionRecord(conversationId: conversationId, rootConversationId: rootId, cwd: cwd, now: now)
        r.rootConversationId = rootId
        if !cwd.isEmpty { r.cwd = cwd } else if isInternalScratchPath(r.cwd) { r.cwd = "" }
        if !workspaces.isEmpty { r.workspacePaths = workspaces }
        if let model = (payload["modelName"] as? String), !model.isEmpty { r.modelName = model }
        if let transcript = (payload["transcriptPath"] as? String), !transcript.isEmpty { r.transcriptPath = transcript }
        if let input = (payload["lastUserInput"] as? String), let short = shortTopic(input) {
            r.topic = short
        }
        r.updatedAt = now

        func set(_ phase: Phase, _ activity: Activity? = nil, detail: String? = nil, message: String? = nil) {
            if r.phase != phase { r.phaseSince = now }
            r.phase = phase
            r.activity = activity
            r.detail = detail
            r.message = message
        }

        func startTurnIfNeeded(reset: Bool = false) {
            if reset || r.turnStartedAt == nil || r.phase == .idle || r.phase == .completed || r.phase == .canceled || r.phase == .error {
                r.turnStartedAt = now
                r.toolCount = 0
                r.inFlight = [:]
            }
        }

        func settleAfterTool(defaultActivity: Activity) {
            if let latest = r.inFlight.values.max(by: { $0.startedAt < $1.startedAt }) {
                set(.working, latest.activity, detail: latest.detail)
            } else {
                set(.working, defaultActivity)
            }
        }

        switch event {
        case "SessionStart":
            r.inFlight = [:]
            if r.phase != .working && r.phase != .waiting {
                set(.idle)
            }

        case "PreInvocation":
            let invNum = (payload["invocationNum"] as? NSNumber)?.intValue ?? 0
            startTurnIfNeeded(reset: invNum == 0)
            if r.phase != .waiting {
                set(.working, .thinking)
            }

        case "PreToolUse":
            startTurnIfNeeded()
            let toolCall = payload["toolCall"] as? [String: Any] ?? [:]
            let toolName = (toolCall["name"] as? String) ?? ""
            let toolId = (toolCall["id"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? UUID().uuidString
            let args = toolCall["args"] as? [String: Any] ?? [:]
            r.toolCount += 1

            if toolName == "ask_question" {
                let msg = describeAskQuestion(args)
                r.inFlight[toolId] = InFlightTool(name: toolName, activity: .working, detail: msg, startedAt: now)
                set(.waiting, nil, detail: nil, message: msg)
            } else {
                let (activity, detail) = classify(tool: toolName, args: args)
                r.inFlight[toolId] = InFlightTool(name: toolName, activity: activity, detail: detail, startedAt: now)
                set(.working, activity, detail: detail)
            }

        case "PostToolUse":
            let toolCall = payload["toolCall"] as? [String: Any] ?? [:]
            let toolName = (toolCall["name"] as? String) ?? ""
            if let id = toolCall["id"] as? String, !id.isEmpty {
                r.inFlight[id] = nil
            } else {
                r.inFlight = [:]
            }
            let toolError = (payload["error"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            if toolName == "ask_question" {
                settleAfterTool(defaultActivity: .thinking)
            } else if r.phase == .working || r.phase == .waiting {
                let next: Activity = (toolError != nil || toolName == "run_command") ? .checkingResults : .thinking
                settleAfterTool(defaultActivity: next)
            }

        case "PostInvocation":
            if r.phase == .working {
                settleAfterTool(defaultActivity: .thinking)
            }

        case "Stop":
            r.inFlight = [:]
            let fullyIdle = (payload["fullyIdle"] as? Bool) ?? true
            let reason = (payload["terminationReason"] as? String) ?? "NO_TOOL_CALL"
            let rawError = (payload["error"] as? String).flatMap { $0.isEmpty ? nil : $0 }

            if !fullyIdle && reason == "NO_TOOL_CALL" {
                set(.working, .backgroundTask, detail: "Waiting for background task")
                return r
            }
            if let start = r.turnStartedAt {
                r.lastTurnDuration = max(now.timeIntervalSince(start), 0)
            }
            r.turnStartedAt = nil

            switch reason {
            case "NO_TOOL_CALL", "TERMINAL_STEP_TYPE", "INJECTED_RESPONSE":
                set(.completed)
            case "USER_CANCELED":
                set(.canceled, message: "by user")
            default:
                let msg = prettifyError(rawError ?? reason)
                set(.error, message: msg)
            }

        default:
            break
        }
        return r
    }

    public static func classify(tool: String, args: [String: Any]) -> (Activity, String?) {
        let rawPath = (args["Path"] as? String) ?? (args["path"] as? String)
        let file = rawPath.map { ($0 as NSString).lastPathComponent }

        switch tool {
        case "read_file":
            return (.reading, file)
        case "write_file":
            return (.writing, file)
        case "edit_file":
            return (.editing, file)
        case "search_web":
            return (.browsing, (args["query"] as? String).map { "“\($0.prefix(36))”" })
        case "run_command":
            if let summary = (args["toolSummary"] as? String), !summary.isEmpty {
                let cmd = (args["CommandLine"] as? String) ?? ""
                let act = classifyCommand(cmd)
                return (act, String(summary.prefix(36)))
            }
            let cmd = (args["CommandLine"] as? String) ?? ""
            return describeCommand(cmd)
        case "invoke_subagent":
            if let role = args["Role"] as? String, !role.isEmpty {
                return (.delegating, String(role.prefix(32)))
            }
            if let list = args["Subagents"] as? [[String: Any]], let first = list.first?["Role"] as? String {
                return (.delegating, list.count > 1 ? "\(first) +\(list.count - 1)" : first)
            }
            return (.delegating, nil)
        case "define_subagent", "send_message", "manage_subagents":
            return (.delegating, nil)
        case "call_mcp_tool":
            let server = (args["ServerName"] as? String) ?? ""
            let tName = (args["ToolName"] as? String) ?? ""
            let label = [server, tName].filter { !$0.isEmpty }.joined(separator: ".")
            return (.usingTool, label.isEmpty ? nil : String(label.prefix(32)))
        case "list_resources", "read_resource":
            return (.reading, (args["ServerName"] as? String))
        case "manage_task":
            return (.backgroundTask, (args["Action"] as? String))
        case "schedule":
            return (.working, "schedule")
        case "generate_image":
            return (.working, "image")
        default:
            if tool.hasPrefix("browser_") {
                return (.browsing, tool.replacingOccurrences(of: "browser_", with: ""))
            }
            if tool.hasPrefix("mcp_") {
                return (.usingTool, String(tool.dropFirst(4).prefix(28)))
            }
            if tool.lowercased().contains("search") {
                let hint = (args["query"] as? String) ?? (args["Query"] as? String) ?? (args["pattern"] as? String) ?? file
                return (.searching, hint.map { String($0.prefix(32)) })
            }
            return (.working, tool.isEmpty ? nil : tool)
        }
    }

    private static let testPattern = try! NSRegularExpression(
        pattern: #"(^|[\s;&|/])(pytest|jest|vitest|mocha|rspec|phpunit|xctest|ctest|tox)\b|\b(swift|go|cargo|dotnet|mix|deno|bun|zig)\s+test\b|\b(npm|pnpm|yarn)\s+(run\s+)?test|\bxcodebuild\b.*\btest\b|\bmake\s+(test|check)\b"#
    )
    private static let buildPattern = try! NSRegularExpression(
        pattern: #"\b(swift|cargo|go|dotnet|zig)\s+build\b|\b(npm|pnpm|yarn)\s+(run\s+)?build\b|\bxcodebuild\b|\btsc\b|^\s*make\b|\bcmake\s+--build\b"#
    )
    private static let reviewPattern = try! NSRegularExpression(
        pattern: #"^\s*git\s+(diff|status|log|show|blame)\b"#
    )
    private static let searchPattern = try! NSRegularExpression(
        pattern: #"(^|[\s;&|])(rg|grep|egrep|fgrep|find|fd)\b"#
    )

    public static func classifyCommand(_ command: String) -> Activity {
        let range = NSRange(command.startIndex..., in: command)
        if testPattern.firstMatch(in: command, range: range) != nil { return .runningTests }
        if buildPattern.firstMatch(in: command, range: range) != nil { return .building }
        if reviewPattern.firstMatch(in: command, range: range) != nil { return .reviewing }
        if searchPattern.firstMatch(in: command, range: range) != nil { return .searching }
        return .runningCommands
    }

    public static func describeCommand(_ command: String) -> (Activity, String?) {
        let firstLine = command.split(separator: "\n").first.map(String.init) ?? command
        let trimmed = firstLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (.runningCommands, nil) }
        return (classifyCommand(trimmed), String(trimmed.prefix(36)))
    }

    public static func describeAskQuestion(_ args: [String: Any]) -> String {
        guard let questions = args["questions"] as? [[String: Any]], let first = questions.first else {
            return "ask_question"
        }
        let optionsCount = (first["options"] as? [Any])?.count ?? 0
        if questions.count > 1 {
            return "\(questions.count) questions · ask_question"
        }
        if optionsCount > 0 {
            return "\(optionsCount) \(optionsCount == 1 ? "option" : "options") · ask_question"
        }
        if let q = first["question"] as? String, !q.isEmpty {
            return String(q.prefix(40))
        }
        return "ask_question"
    }

    public static func shortTopic(_ raw: String) -> String? {
        let stripped = raw
            .replacingOccurrences(of: "<USER_REQUEST>", with: "")
            .replacingOccurrences(of: "</USER_REQUEST>", with: "")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stripped.isEmpty else { return nil }
        let words = stripped.split(whereSeparator: { $0.isWhitespace }).prefix(4).map(String.init)
        let joined = words.joined(separator: " ")
        return joined.count > 26 ? String(joined.prefix(25)) + "…" : joined
    }

    public static func prettifyError(_ raw: String) -> String {
        let upper = raw.uppercased()
        if upper == "MAX_INVOCATIONS" { return "Max invocations" }
        if upper == "MAX_FORCED_INVOCATIONS" { return "Max continuations" }
        if upper == "MAX_TOKEN_BUDGET_EXCEEDED" { return "Token budget exceeded" }
        if upper == "TERMINAL_CUSTOM_HOOK" { return "Stopped by hook" }
        if upper == "ERROR" { return "Agent error" }
        let lower = raw.lowercased()
        if lower.contains("rate") { return "Rate limit" }
        if lower.contains("auth") { return "Auth failed" }
        if lower.contains("network") || lower.contains("connect") { return "Connection error" }
        return String(raw.prefix(38))
    }

    public static func shortModelName(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        let parts = raw
            .replacingOccurrences(of: "-", with: " ")
            .split(separator: " ")
            .map(String.init)
        if parts.isEmpty { return raw }
        return parts.map { word in
            if word.first?.isNumber == true { return word }
            return word.prefix(1).uppercased() + word.dropFirst()
        }.joined(separator: " ")
    }

    public static func outputJSON(forHookEvent event: String) -> String {
        if event == "Stop" {
            return "{\"decision\":\"allow\"}"
        }
        return "{}"
    }
}
