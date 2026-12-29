import AppKit
import CPty
import ReplayCore

/// Everything the recorder learns from the browser.
enum BrowserUpdate {
    case event(ReplayEvent)
    case requestFinished(id: UUID, status: Int?, duration: Double, error: String?)
    case responseBody(id: UUID, body: String)
    case frame(Frame)
    /// `failed` means Chrome is showing its own error page instead.
    case page(url: String, failed: Bool)
    case pageTitle(String, url: String)
    case closed
}

/// A Chrome window with its own profile, controlled over a private pipe.
/// A pipe is used instead of a debugging port so other local processes can't connect to it.
final class ChromeBrowser: @unchecked Sendable {
    struct LaunchError: LocalizedError {
        var errorDescription: String?
    }

    private typealias JSON = [String: Any]
    private struct PendingRequest { var event: ReplayEvent; var started: Double; var status: Int?; var shown: Bool }

    private static let applications = ["Google Chrome", "Chromium", "Microsoft Edge", "Brave Browser"]
    private static let world = "instant-replay"
    private static let binding = "__instantReplay"

    private let queue = DispatchQueue(label: "chrome")
    private let onUpdate: @Sendable (BrowserUpdate) -> Void
    private var pid: pid_t = 0
    private var writeFD: Int32 = -1
    private var nextID = 0
    private var replies: [Int: (JSON) -> Void] = [:]
    private var sessions: [String: String] = [:]  // session id -> target id
    private var requests: [String: PendingRequest] = [:]
    private var pendingURL: URL?
    /// Tabs that have drawn their page. Until then, the newest frame waits in `heldFrames`.
    private var painted: Set<String> = []
    private var heldFrames: [String: Data] = [:]
    private var attachTimes: [String: Date] = [:]

    init(onUpdate: @escaping @Sendable (BrowserUpdate) -> Void) { self.onUpdate = onUpdate }

    func launch(url: URL) throws {
        let executable = Self.applications
            .flatMap { name in ["/Applications", NSHomeDirectory() + "/Applications"].map { "\($0)/\(name).app/Contents/MacOS/\(name)" } }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
        guard let executable else {
            throw LaunchError(errorDescription: "Instant Replay needs Google Chrome, Edge, Brave or Chromium in your Applications folder.")
        }
        let arguments = [
            executable, "--remote-debugging-pipe", "--user-data-dir=\(Paths.browserProfile.path)",
            "--no-first-run", "--no-default-browser-check", "--hide-crash-restore-bubble",
            "--disable-backgrounding-occluded-windows", "--window-size=1280,860", "about:blank",
        ]
        var argv = arguments.map { strdup($0) }
        argv.append(nil)
        defer { argv.forEach { free($0) } }
        var readFD: Int32 = -1
        let error = cpty_spawn_with_pipes(executable, argv, &pid, &writeFD, &readFD)
        guard error == 0 else { throw LaunchError(errorDescription: "Chrome couldn't start: \(String(cString: strerror(error)))") }

        pendingURL = url
        let fd = readFD, child = pid
        Thread { [weak self] in
            Self.readMessages(fd) { message in self?.queue.async { self?.receive(message) } }
            close(fd)
            var status: Int32 = 0
            waitpid(child, &status, 0)
            self?.queue.async { self?.finish() }
        }.start()
        queue.async { self.send("Target.setDiscoverTargets", ["discover": true]) }
    }

    func open(_ url: URL) {
        queue.async { self.send("Target.createTarget", ["url": url.absoluteString]) }
    }

    /// Takes the page that's already open somewhere else.
    func navigate(to url: URL) {
        queue.async {
            if let session = self.sessions.keys.first { self.send("Page.navigate", ["url": url.absoluteString], session: session) }
        }
    }

    /// Brings the recorded window forward, so it isn't mistaken for the user's usual browser.
    @MainActor func activate() {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }
        if NSApp.isActive { NSApp.yieldActivation(to: app) }
        app.activate(options: .activateAllWindows)
        queue.async { if let session = self.sessions.keys.first { self.send("Page.bringToFront", session: session) } }
    }

    func quit() {
        queue.async { self.send("Browser.close") }
    }

    // MARK: Transport

    private static func readMessages(_ fd: Int32, _ handle: (JSON) -> Void) {
        var pending = Data()
        var chunk = [UInt8](repeating: 0, count: 262_144)
        while true {
            let count = read(fd, &chunk, chunk.count)
            if count < 0 && errno == EINTR { continue }
            if count <= 0 { return }
            var start = 0
            for index in 0..<count where chunk[index] == 0 {
                pending.append(contentsOf: chunk[start..<index])
                if let message = try? JSONSerialization.jsonObject(with: pending) as? JSON { handle(message) }
                pending.removeAll(keepingCapacity: true)
                start = index + 1
            }
            pending.append(contentsOf: chunk[start..<count])
        }
    }

    private func send(_ method: String, _ params: JSON = [:], session: String? = nil, reply: ((JSON) -> Void)? = nil) {
        guard writeFD >= 0 else { return }
        nextID += 1
        var message: JSON = ["id": nextID, "method": method, "params": params]
        if let session { message["sessionId"] = session }
        if let reply { replies[nextID] = reply }
        guard var data = try? JSONSerialization.data(withJSONObject: message) else { return }
        data.append(0)
        _ = UnixSocket.writeAll(writeFD, data)
    }

    private func finish() {
        guard writeFD >= 0 else { return }
        close(writeFD)
        writeFD = -1
        onUpdate(.closed)
    }

    // MARK: Messages

    private func receive(_ message: JSON) {
        if let id = message["id"] as? Int {
            replies.removeValue(forKey: id)?(message["result"] as? JSON ?? [:])
            return
        }
        guard let method = message["method"] as? String else { return }
        let params = message["params"] as? JSON ?? [:]
        let session = message["sessionId"] as? String

        switch method {
        case "Target.targetCreated":
            guard let info = params["targetInfo"] as? JSON, info["type"] as? String == "page",
                  let target = info["targetId"] as? String, !sessions.values.contains(target),
                  !((info["url"] as? String ?? "").hasPrefix("devtools://")) else { return }
            send("Target.attachToTarget", ["targetId": target, "flatten": true]) { [weak self] result in
                if let session = result["sessionId"] as? String { self?.attach(session, target: target) }
            }
        case "Target.detachedFromTarget":
            if let id = params["sessionId"] as? String {
                sessions[id] = nil
                painted.remove(id)
                attachTimes[id] = nil
                heldFrames[id] = nil
            }
            // On macOS Chrome keeps running with no windows, which would leave us "recording" nothing.
            if sessions.isEmpty { send("Browser.close") }
        default:
            if let session { receivePage(method, params, session) }
        }
    }

    private func attach(_ session: String, target: String) {
        sessions[session] = target
        attachTimes[session] = .now
        send("Page.enable", session: session)
        send("Page.setLifecycleEventsEnabled", ["enabled": true], session: session)
        send("Runtime.enable", session: session)
        send("Network.enable", session: session)
        send("Log.enable", session: session)
        // The script and its callback live in an isolated world, so the page can't see or call them.
        send("Runtime.addBinding", ["name": Self.binding, "executionContextName": Self.world], session: session)
        send("Page.addScriptToEvaluateOnNewDocument", [
            "source": Self.script, "worldName": Self.world, "runImmediately": true,
        ], session: session)
        send("Page.startScreencast", [
            "format": "jpeg", "quality": 75, "maxWidth": 1600, "maxHeight": 1200, "everyNthFrame": 1,
        ], session: session)
        if let url = pendingURL {
            pendingURL = nil
            send("Page.navigate", ["url": url.absoluteString], session: session)
        }
    }

    private func receivePage(_ method: String, _ params: JSON, _ session: String) {
        switch method {
        case "Page.screencastFrame":
            if let text = params["data"] as? String, let data = Data(base64Encoded: text) {
                // Never hold frames for long: an odd first frame is better than no video.
                if Date.now.timeIntervalSince(attachTimes[session] ?? .distantPast) > 3 {
                    painted.insert(session)
                    heldFrames[session] = nil
                }
                if painted.contains(session) { onUpdate(.frame(Frame(time: .now, data: data))) } else { heldFrames[session] = data }
            }
            // Chrome sends the next frame only after this reply, which caps the rate at about 12 a second.
            let id = params["sessionId"] as? Int ?? 0
            queue.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                self?.send("Page.screencastFrameAck", ["sessionId": id], session: session)
            }

        case "Page.lifecycleEvent":
            // Skips the empty window shown while the first page loads, which never reports a paint.
            guard params["name"] as? String == "firstPaint", !painted.contains(session) else { return }
            // A frame of the empty window can still arrive just after the paint, so let the frames settle and keep the last.
            let time = Date.now
            queue.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self, attachTimes[session] != nil, painted.insert(session).inserted else { return }
                if let data = heldFrames.removeValue(forKey: session) { onUpdate(.frame(Frame(time: time, data: data))) }
            }

        case "Page.frameNavigated":
            guard let frame = params["frame"] as? JSON, frame["parentId"] == nil else { return }
            // When a page can't be reached, "url" is the address of Chrome's error page.
            let failedURL = frame["unreachableUrl"] as? String
            navigated(to: failedURL ?? frame["url"] as? String ?? "", failed: failedURL != nil)
        case "Page.navigatedWithinDocument":
            navigated(to: params["url"] as? String ?? "")

        case "Runtime.bindingCalled":
            guard params["name"] as? String == Self.binding, let payload = params["payload"] as? String,
                  let value = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? JSON else { return }
            if let pageTitle = value["pageTitle"] as? String, let url = value["url"] as? String {
                onUpdate(.pageTitle(pageTitle, url: url))
            }
            guard let title = value["title"] as? String else { return }
            onUpdate(.event(ReplayEvent(kind: .action, title: title, detail: value["detail"] as? String)))

        case "Runtime.consoleAPICalled":
            let type = params["type"] as? String ?? "log"
            guard !["clear", "endGroup", "profile", "profileEnd"].contains(type) else { return }
            let text = (params["args"] as? [JSON] ?? []).map(Self.describe).joined(separator: " ")
            guard !text.isEmpty else { return }
            let level: EventLevel = type == "error" || type == "assert" ? .error : type == "warning" ? .warning : .info
            let stack = Self.stack(params["stackTrace"] as? JSON)
            onUpdate(.event(Self.consoleEvent(level, text, stack: level == .info ? nil : stack)))

        case "Runtime.exceptionThrown":
            let details = params["exceptionDetails"] as? JSON ?? [:]
            let exception = details["exception"] as? JSON
            let text = exception?["description"] as? String ?? exception.map(Self.describe)
                ?? details["text"] as? String ?? "Uncaught error"
            onUpdate(.event(Self.consoleEvent(.error, "Uncaught " + text, stack: Self.stack(details["stackTrace"] as? JSON))))

        case "Log.entryAdded":
            guard let entry = params["entry"] as? JSON, entry["source"] as? String != "network",
                  let text = entry["text"] as? String else { return }
            let level = entry["level"] as? String
            onUpdate(.event(Self.consoleEvent(
                level == "error" ? .error : level == "warning" ? .warning : .info, text, stack: nil)))

        case "Network.requestWillBeSent": requestStarted(params, session)
        case "Network.responseReceived":
            let key = session + (params["requestId"] as? String ?? "")
            requests[key]?.status = (params["response"] as? JSON)?["status"] as? Int
        case "Network.loadingFinished", "Network.loadingFailed": requestEnded(params, session)
        default: break
        }
    }

    private func navigated(to url: String, failed: Bool = false) {
        guard !url.isEmpty, url != "about:blank" else { return }
        onUpdate(.page(url: url, failed: failed))
        onUpdate(.event(ReplayEvent(kind: .navigation, title: Self.shortURL(url), detail: url)))
    }

    private func requestStarted(_ params: JSON, _ session: String) {
        guard let id = params["requestId"] as? String, let request = params["request"] as? JSON,
              let url = request["url"] as? String, url.hasPrefix("http") else { return }
        let method = request["method"] as? String ?? "GET"
        let event = ReplayEvent(kind: .request, title: "\(method) \(Self.shortURL(url))", detail: url)
        // Images, scripts and styles only matter when they fail, so those stay out of the timeline until then.
        let shown = ["XHR", "Fetch"].contains(params["type"] as? String ?? "")
        requests[session + id] = PendingRequest(event: event, started: params["timestamp"] as? Double ?? 0, shown: shown)
        if shown { onUpdate(.event(event)) }
    }

    private func requestEnded(_ params: JSON, _ session: String) {
        let id = params["requestId"] as? String ?? ""
        guard let request = requests.removeValue(forKey: session + id) else { return }
        let canceled = params["canceled"] as? Bool ?? false
        let error = canceled ? nil : params["errorText"] as? String
        let failed = error != nil || (request.status ?? 0) >= 400
        if !request.shown {
            guard failed else { return }
            onUpdate(.event(request.event))
        }
        let duration = max(0, (params["timestamp"] as? Double ?? request.started) - request.started)
        onUpdate(.requestFinished(id: request.event.id, status: request.status, duration: duration, error: error))

        guard failed, error == nil else { return }
        send("Network.getResponseBody", ["requestId": id], session: session) { [weak self] result in
            guard let body = result["body"] as? String, !body.isEmpty, result["base64Encoded"] as? Bool != true else { return }
            self?.onUpdate(.responseBody(id: request.event.id, body: String(body.prefix(4000))))
        }
    }

    // MARK: Formatting

    private static func consoleEvent(_ level: EventLevel, _ text: String, stack: String?) -> ReplayEvent {
        let title = String(text.split(separator: "\n").first ?? "").prefix(500)
        let hasMore = text.count > title.count
        // An Error's description already includes its stack.
        let detail = hasMore ? String(text.prefix(8000)) : [text, stack].compactMap { $0 }.joined(separator: "\n")
        return ReplayEvent(kind: .console, level: level, title: String(title), detail: detail == title ? nil : detail)
    }

    private static func describe(_ object: JSON) -> String {
        if let value = object["value"] {
            if let text = value as? String { return text }
            if object["type"] as? String == "boolean" { return (value as? Bool) == true ? "true" : "false" }
            if value is NSNull { return "null" }
            return "\(value)"
        }
        if let preview = object["preview"] as? JSON, let properties = preview["properties"] as? [JSON] {
            let isArray = object["subtype"] as? String == "array"
            let isError = object["subtype"] as? String == "error"
            if !isError {
                let body = properties.map {
                    let value = $0["value"] as? String ?? "…"
                    return isArray ? value : "\($0["name"] as? String ?? "?"): \(value)"
                }.joined(separator: ", ")
                let more = preview["overflow"] as? Bool == true ? ", …" : ""
                return isArray ? "[\(body)\(more)]" : "{\(body)\(more)}"
            }
        }
        return object["description"] as? String ?? object["type"] as? String ?? ""
    }

    private static func stack(_ trace: JSON?) -> String? {
        guard let frames = trace?["callFrames"] as? [JSON], !frames.isEmpty else { return nil }
        return frames.prefix(10).map {
            let name = $0["functionName"] as? String ?? ""
            let line = ($0["lineNumber"] as? Int ?? 0) + 1, column = ($0["columnNumber"] as? Int ?? 0) + 1
            return "    at \(name.isEmpty ? "(anonymous)" : name) (\($0["url"] as? String ?? ""):\(line):\(column))"
        }.joined(separator: "\n")
    }

    static func shortURL(_ text: String) -> String {
        guard let url = URLComponents(string: text) else { return text }
        let path = (url.path.isEmpty ? "/" : url.path) + (url.query.map { "?" + $0 } ?? "")
        let isLocal = ["localhost", "127.0.0.1", "[::1]"].contains(url.host ?? "")
        return isLocal ? path : (url.host ?? "") + path
    }

    /// Reports the page's title, clicks, form submissions, and what sliders, checkboxes and menus were set to.
    /// It never reads what was typed.
    private static let script = """
    (() => {
      // A page that is still loading when the recorder connects can be given this script twice.
      if (globalThis.instantReplayIsRecording) return;
      globalThis.instantReplayIsRecording = true;
      const post = (message) => { try { \(binding)(JSON.stringify(message)) } catch {} };
      const send = (title, detail) => post({ title, detail });
      if (window === top) {
        // Chrome doesn't announce title changes, and single-page apps set theirs late.
        let last = '';
        const report = () => {
          const key = document.title + location.href;
          if (document.title && key !== last) { last = key; post({ pageTitle: document.title, url: location.href }); }
        };
        addEventListener('DOMContentLoaded', () => {
          report();
          if (document.head) new MutationObserver(report).observe(document.head, { childList: true, subtree: true, characterData: true });
        });
      }
      // A label can wrap its control, whose own text (such as a menu's options) isn't part of the name.
      const labelText = (el) => {
        const copy = el.labels?.[0]?.cloneNode(true);
        copy?.querySelectorAll('select, textarea, button').forEach((control) => control.remove());
        return copy?.textContent.trim();
      };
      const label = (el) => {
        const text = el.getAttribute('aria-label')
          || (/^(INPUT|TEXTAREA|SELECT)$/.test(el.tagName)
              ? (['button', 'submit', 'reset'].includes(el.type) ? el.value : (labelText(el) || el.placeholder || el.name))
              : el.innerText)
          || el.title || el.id || '';
        return text.trim().replace(/\\s+/g, ' ').slice(0, 60);
      };
      const kinds = { range: 'slider', checkbox: 'checkbox', radio: 'option', 'select-one': 'menu', 'select-multiple': 'menu' };
      const describe = (el) => {
        const name = label(el);
        const kind = kinds[el.type];
        return [kind, name ? '“' + name + '”' : kind ? '' : el.tagName.toLowerCase()].filter(Boolean).join(' ');
      };
      const path = (el) => {
        const parts = [];
        for (let n = el; n && n.nodeType === 1 && parts.length < 5; n = n.parentElement) {
          parts.unshift(n.tagName.toLowerCase() + (n.id ? '#' + n.id : '')
            + [...n.classList].slice(0, 2).map((c) => '.' + c).join(''));
          if (n.id) break;
        }
        return parts.join(' > ');
      };
      addEventListener('click', (e) => {
        const origin = e.composedPath()[0];
        if (!(origin instanceof Element)) return;
        const el = origin.closest('button, a, input, select, textarea, label, summary, [role], [onclick]') || origin;
        send('Click ' + describe(el), path(el));
      }, true);
      addEventListener('change', (e) => {
        const el = e.composedPath()[0];
        if (!(el instanceof Element)) return;
        if (el.type === 'range') send('Set ' + describe(el) + ' to ' + el.value, path(el));
        else if (el.type === 'checkbox') send('Turn ' + (el.checked ? 'on ' : 'off ') + describe(el), path(el));
        else if (el.tagName === 'SELECT') {
          const chosen = [...el.selectedOptions].map((o) => o.text.trim()).join(', ').slice(0, 60);
          send('Choose “' + chosen + '” in ' + describe(el), path(el));
        }
      }, true);
      addEventListener('submit', (e) => {
        if (e.target instanceof Element) send('Submit form', path(e.target));
      }, true);
    })();
    """
}
