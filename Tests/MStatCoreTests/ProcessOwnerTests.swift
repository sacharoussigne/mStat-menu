import Testing
@testable import MStatCore

@Suite struct ProcessOwnerTests {
    @Test func outermostApp() {
        #expect(ProcessOwnerResolver.outermostApp(
            "/Applications/GitKraken.app/Contents/Frameworks/GitKraken Helper (Renderer).app/Contents/MacOS/GitKraken Helper (Renderer)")
            == "/Applications/GitKraken.app")
        #expect(ProcessOwnerResolver.outermostApp("/Applications/Safari.app/Contents/MacOS/Safari") == "/Applications/Safari.app")
        #expect(ProcessOwnerResolver.outermostApp("/usr/bin/swift") == nil)
    }

    @Test func servicesAndHelpers() {
        #expect(ProcessOwnerResolver.isServiceOrHelper(
            "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/com.apple.WebKit.WebContent.xpc/Contents/MacOS/x"))
        #expect(!ProcessOwnerResolver.isServiceOrHelper("/opt/homebrew/bin/node"))
    }

    @Test func aggregatesByApp() {
        let list = [
            ProcessUsage(pid: 1, name: "GitKraken", cpu: 0.10, memory: 100, appPath: "/Applications/GitKraken.app"),
            ProcessUsage(pid: 2, name: "GitKraken", cpu: 0.30, memory: 300, diskRead: 5, appPath: "/Applications/GitKraken.app"),
            ProcessUsage(pid: 3, name: "mdworker", cpu: 0.05, memory: 10),
            ProcessUsage(pid: 4, name: "mdworker", cpu: 0.05, memory: 10),
            ProcessUsage(pid: 5, name: "node", cpu: 0.5, memory: 50),
        ]
        let g = ProcessAggregator.byOwner(list)
        #expect(g.count == 3)
        let gk = g.first { $0.name == "GitKraken" }!
        #expect(abs(gk.cpu - 0.4) < 1e-9 && gk.memory == 400 && gk.count == 2 && gk.diskRead == 5)
        #expect(g.first { $0.name == "mdworker" }?.count == 2)
    }
}

@Suite struct ReadableNameTests {
    @Test func versionNamedBinaries() {
        #expect(ProcessOwnerResolver.readableName("2.1.346", path: "/Users/x/.local/share/claude/versions/2.1.346") == "claude")
        #expect(ProcessOwnerResolver.readableName("node", path: "/opt/homebrew/bin/node") == "node")
        #expect(ProcessOwnerResolver.readableName("1.0", path: "/1.0") == "1.0")
    }
}
