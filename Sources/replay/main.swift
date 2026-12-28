import CPty
import Foundation
import ReplayCore

let usage = """
Usage:
  replay run <command> [args...]   Run a command and stream its output to Instant Replay
  replay open <url>                Open a page in the recorded browser
  replay save                      Save the last minute

"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("replay: \(message)\n".utf8))
    exit(1)
}

/// Starts the app this command ships inside, without bringing it to the front.
func launchApp() {
    var size: UInt32 = 4096
    var path = [CChar](repeating: 0, count: Int(size))
    guard _NSGetExecutablePath(&path, &size) == 0 else { return }
    let executable = URL(fileURLWithPath: String(cString: path)).resolvingSymlinksInPath()
    let bundle = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    guard bundle.pathExtension == "app" else { return }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    process.arguments = ["-g", bundle.path]
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try? process.run()
}

func connectWaiting() -> Int32? {
    if let fd = UnixSocket.connect(Paths.socket) { return fd }
    launchApp()
    for _ in 0..<50 {
        usleep(100_000)
        if let fd = UnixSocket.connect(Paths.socket) { return fd }
    }
    return nil
}

/// Sends messages in the background. The wrapped command never waits for the app:
/// if the app is missing or slow, messages are dropped and the connection is retried.
final class Sender: @unchecked Sendable {
    private let hello: WireMessage
    private let condition = NSCondition()
    private var queue: [WireMessage] = []
    private var finished = false
    private let done = DispatchSemaphore(value: 0)

    init(hello: WireMessage) {
        self.hello = hello
        Thread { [self] in loop() }.start()
    }

    func send(_ message: WireMessage) {
        condition.withLock {
            if queue.count >= 5000 { queue.removeFirst(1000) }
            queue.append(message)
            condition.signal()
        }
    }

    func finish() {
        condition.withLock { finished = true; condition.signal() }
        _ = done.wait(timeout: .now() + 1)
    }

    private func loop() {
        defer { done.signal() }
        var fd = UnixSocket.connect(Paths.socket)
        if fd == nil { launchApp() }
        var greeted = false
        while true {
            if fd == nil { fd = UnixSocket.connect(Paths.socket); greeted = false }
            if let open = fd {
                if !greeted {
                    greeted = UnixSocket.writeAll(open, hello.encoded())
                    if !greeted { close(open); fd = nil; continue }
                }
                condition.lock()
                if queue.isEmpty && !finished { condition.wait() }
                let batch = queue
                queue.removeAll()
                let stop = finished
                condition.unlock()
                for (index, message) in batch.enumerated() where !UnixSocket.writeAll(open, message.encoded()) {
                    condition.withLock { queue.insert(contentsOf: batch[index...], at: 0) }
                    close(open)
                    fd = nil
                    break
                }
                if stop { return }
            } else {
                if condition.withLock({ finished }) { return }
                usleep(300_000)
            }
        }
    }
}

func windowSize() -> winsize {
    var size = winsize()
    for fd in [STDOUT_FILENO, STDIN_FILENO, STDERR_FILENO] where ioctl(fd, TIOCGWINSZ, &size) == 0 && size.ws_col > 0 {
        return size
    }
    return winsize(ws_row: 24, ws_col: 80, ws_xpixel: 0, ws_ypixel: 0)
}

func run(_ command: [String]) -> Never {
    // Fork before starting any thread. A thread caught mid-setup by the fork can crash the child.
    var master: Int32 = -1
    var argv = command.map { strdup($0) }
    argv.append(nil)
    let size = windowSize()
    let child = cpty_spawn(argv, size.ws_row, size.ws_col, &master)
    guard child > 0 else { fail("could not start \(command[0])") }

    let sender = Sender(hello: WireMessage(
        .hello, text: Redactor.redact(command.joined(separator: " ")), cwd: FileManager.default.currentDirectoryPath))

    // Pass keys straight through so Ctrl-C and interactive prompts reach the command.
    var original = termios()
    let interactive = isatty(STDIN_FILENO) == 1 && tcgetattr(STDIN_FILENO, &original) == 0
    if interactive {
        var raw = original
        cfmakeraw(&raw)
        tcsetattr(STDIN_FILENO, TCSANOW, &raw)
    } else {
        // Piped input shouldn't be echoed back into the output.
        var settings = termios()
        if tcgetattr(master, &settings) == 0 {
            settings.c_lflag &= ~tcflag_t(ECHO)
            tcsetattr(master, TCSANOW, &settings)
        }
    }

    var sources: [DispatchSourceSignal] = []
    let signals = DispatchQueue(label: "signals")
    for number in [SIGWINCH, SIGTERM, SIGHUP, SIGINT] {
        signal(number, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: number, queue: signals)
        source.setEventHandler {
            if number == SIGWINCH {
                let size = windowSize()
                cpty_resize(master, size.ws_row, size.ws_col)
            } else {
                kill(-child, number)
            }
        }
        source.resume()
        sources.append(source)
    }

    var lines = LineAssembler()
    var buffer = [UInt8](repeating: 0, count: 65_536)
    var polls = [
        pollfd(fd: master, events: Int16(POLLIN), revents: 0),
        pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0),
    ]
    while true {
        if poll(&polls, 2, -1) < 0 {
            if errno == EINTR { continue }
            break
        }
        if polls[0].revents != 0 {
            let count = read(master, &buffer, buffer.count)
            if count < 0 && errno == EINTR { continue }
            if count <= 0 { break }
            let data = Data(buffer[0..<count])
            _ = UnixSocket.writeAll(STDOUT_FILENO, data)
            for line in lines.append(data) { sender.send(WireMessage(.line, text: line)) }
        }
        if polls[1].revents != 0 {
            let count = read(STDIN_FILENO, &buffer, buffer.count)
            if count > 0 {
                _ = UnixSocket.writeAll(master, Data(buffer[0..<count]))
            } else if count == 0 || errno != EINTR {
                polls[1].fd = -1
                if !interactive { _ = UnixSocket.writeAll(master, Data([4])) }
            }
        }
    }

    var status: Int32 = 0
    while waitpid(child, &status, 0) < 0 && errno == EINTR {}
    if interactive { tcsetattr(STDIN_FILENO, TCSANOW, &original) }
    let code = cpty_exit_code(status)
    if let rest = lines.flush() { sender.send(WireMessage(.line, text: rest)) }
    sender.send(WireMessage(.exit, code: code))
    sender.finish()
    exit(code)
}

func sendOnce(_ message: WireMessage) -> Never {
    guard let fd = connectWaiting() else { fail("Instant Replay isn't running") }
    exit(UnixSocket.writeAll(fd, message.encoded()) ? 0 : 1)
}

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "run" where arguments.count > 1: run(Array(arguments.dropFirst()))
case "save" where arguments.count == 1: sendOnce(WireMessage(.save))
case "open" where arguments.count == 2: sendOnce(WireMessage(.open, text: arguments[1]))
case "help", "--help", "-h": print(usage, terminator: "")
default:
    FileHandle.standardError.write(Data(usage.utf8))
    exit(64)
}
