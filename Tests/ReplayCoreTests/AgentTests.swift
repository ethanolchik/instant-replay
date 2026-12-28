import Foundation
import Testing
@testable import ReplayCore

@Test func linksCarryTheWholeMessage() throws {
    let prompt = "Fix this: a+b & c;\n\"50%\" “Time” #1"
    for app in [AgentApp.claude, .codex] {
        let link = try #require(app.link(prompt: prompt, project: "/Users/me/my app"))
        let items = try #require(URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items.first?.value == prompt)
        #expect(!link.absoluteString.contains("+"))
        #expect(items.last?.value == "/Users/me/my app")
    }
}

@Test func findsAgentsInTheForegroundOfATerminal() {
    let (agents, parents) = TerminalAgent.parse("""
          501     1 ??       S    /Applications/Utilities/Terminal.app/Contents/MacOS/Terminal
          600   501 ttys001  Ss   -zsh
          601   600 ttys001  S+   node /opt/homebrew/bin/pi --model x
          602   601 ttys001  S+   node /opt/homebrew/bin/pi worker
          700   501 ttys002  S+   npm run dev pi
          710   501 ttys003  T    claude
          720   501 ttys004  S+   claude --continue
          730     1 ??       S    /Applications/Claude.app/Contents/Helpers/claude
        """)
    #expect(agents == [TerminalAgent(name: "Pi", pid: 601, tty: "ttys001"),
                       TerminalAgent(name: "Claude Code", pid: 720, tty: "ttys004")])
    #expect(parents[601] == 600)
}

@Test func recognisesTheTerminalVersionsHoweverTheyWereInstalled() {
    let commands = [
        "claude", "/Users/me/.local/bin/claude --continue", "node /opt/homebrew/bin/codex", "/opt/homebrew/bin/codex resume",
        "opencode", "/Users/me/.opencode/bin/opencode", "node /opt/homebrew/bin/gemini", "/usr/bin/python3 /usr/local/bin/aider",
    ]
    let output = commands.enumerated().map { "\(100 + $0) 1 ttys00\($0) S+ \($1)" }.joined(separator: "\n")
    #expect(TerminalAgent.parse(output).agents.map(\.name) == [
        "Claude Code", "Claude Code", "Codex", "Codex", "OpenCode", "OpenCode", "Gemini", "Aider",
    ])
}
