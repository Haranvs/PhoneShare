// PhoneShare — menu-bar app that shares the Mac's internet to an Android phone over USB
// using gnirehtet (reverse tethering via adb + Android VpnService).

import Cocoa
import IOKit.pwr_mgt

let brewBin = "/opt/homebrew/bin"
let gnirehtetPath = "\(brewBin)/gnirehtet"
let adbPath = "\(brewBin)/adb"

enum PhoneState { case none, unauthorized, connected }

final class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var relay: Process?
    var phoneState: PhoneState = .none
    var tunnelUp = false
    var pollTimer: Timer?
    var sleepAssertion: IOPMAssertionID = 0   // 0 = not holding one

    /// While the phone is using the Mac's internet, stop the Mac from idle-sleeping
    /// (sleep turns Wi-Fi off). The display is still allowed to turn off.
    func updateSleepAssertion(keepAwake: Bool) {
        if keepAwake && sleepAssertion == 0 {
            var id: IOPMAssertionID = 0
            let ok = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "PhoneShare is sharing internet with a phone" as CFString, &id)
            if ok == kIOReturnSuccess { sleepAssertion = id }
        } else if !keepAwake && sleepAssertion != 0 {
            IOPMAssertionRelease(sleepAssertion)
            sleepAssertion = 0
        }
    }

    let statusLine = NSMenuItem(title: "Checking…", action: nil, keyEquivalent: "")
    let phoneLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    let awakeLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    let toggleItem = NSMenuItem(title: "Start Sharing", action: #selector(toggleSharing), keyEquivalent: "s")
    let autoStartItem = NSMenuItem(title: "Start Sharing When App Opens", action: #selector(toggleAutoStart), keyEquivalent: "")

    var autoStart: Bool {
        get { UserDefaults.standard.object(forKey: "autoStart") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "autoStart") }
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        let menu = NSMenu()
        statusLine.isEnabled = false
        phoneLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(phoneLine)
        awakeLine.isEnabled = false
        menu.addItem(awakeLine)
        menu.addItem(.separator())
        toggleItem.target = self
        menu.addItem(toggleItem)
        menu.addItem(.separator())
        autoStartItem.target = self
        menu.addItem(autoStartItem)
        let quit = NSMenuItem(title: "Quit PhoneShare", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        statusItem.menu = menu

        guard FileManager.default.isExecutableFile(atPath: gnirehtetPath),
              FileManager.default.isExecutableFile(atPath: adbPath) else {
            statusLine.title = "gnirehtet or adb not installed"
            toggleItem.isEnabled = false
            refreshUI()
            return
        }

        pollTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.pollPhone() }
        pollPhone()
        if autoStart { startSharing() }
        refreshUI()
    }

    // MARK: - Sharing

    @objc func toggleSharing() {
        if relay != nil { stopSharing() } else { startSharing() }
    }

    func startSharing() {
        guard relay == nil else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: gnirehtetPath)
        // autorun: runs the relay and starts the phone side whenever a phone is plugged in,
        // so unplugging and replugging the cable just works.
        p.arguments = ["autorun"]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "\(brewBin):/usr/bin:/bin:/usr/sbin:/sbin"
        p.environment = env

        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            DispatchQueue.main.async { self?.handleLog(text) }
        }
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                pipe.fileHandleForReading.readabilityHandler = nil
                self?.relay = nil
                self?.tunnelUp = false
                self?.refreshUI()
            }
        }
        do {
            try p.run()
            relay = p
        } catch {
            statusLine.title = "Could not start: \(error.localizedDescription)"
        }
        refreshUI()
    }

    func stopSharing() {
        relay?.terminate()
        relay = nil
        tunnelUp = false
        // Turn off the VPN on the phone too, so it goes back to its own connection.
        runQuiet(gnirehtetPath, ["stop"])
        refreshUI()
    }

    func handleLog(_ text: String) {
        if text.contains("connected") && text.contains("Client #") && !text.contains("disconnected") {
            tunnelUp = true
        }
        if text.contains("disconnected") { tunnelUp = false }
        refreshUI()
    }

    // MARK: - Phone detection

    func pollPhone() {
        DispatchQueue.global(qos: .utility).async {
            let out = self.runCapture(adbPath, ["devices"])
            var state = PhoneState.none
            for line in out.split(separator: "\n").dropFirst() {
                if line.hasSuffix("\tdevice") { state = .connected; break }
                if line.hasSuffix("\tunauthorized") { state = .unauthorized }
            }
            DispatchQueue.main.async {
                self.phoneState = state
                if state != .connected { self.tunnelUp = false }
                self.refreshUI()
            }
        }
    }

    // MARK: - UI

    func refreshUI() {
        let sharing = relay != nil
        let symbol: String
        if sharing && tunnelUp && phoneState == .connected {
            statusLine.title = "Sharing Mac internet to phone"
            symbol = "iphone.radiowaves.left.and.right"
        } else if sharing {
            statusLine.title = "Sharing on — waiting for phone"
            symbol = "iphone.gen3.radiowaves.left.and.right"
        } else {
            statusLine.title = "Sharing off"
            symbol = "iphone.slash"
        }
        switch phoneState {
        case .connected: phoneLine.title = "Phone: connected by USB"
        case .unauthorized: phoneLine.title = "Phone: tap “Allow USB debugging” on it"
        case .none: phoneLine.title = "Phone: not plugged in"
        }
        toggleItem.title = sharing ? "Stop Sharing" : "Start Sharing"
        let keepAwake = sharing && phoneState == .connected
        updateSleepAssertion(keepAwake: keepAwake)
        awakeLine.title = keepAwake ? "Mac stays awake (screen can turn off)" : "Mac can sleep normally"
        autoStartItem.state = autoStart ? .on : .off

        if let button = statusItem.button {
            let img = NSImage(systemSymbolName: symbol, accessibilityDescription: statusLine.title)
                ?? NSImage(systemSymbolName: "iphone", accessibilityDescription: nil)
            img?.isTemplate = true
            button.image = img
            button.appearsDisabled = !(sharing && tunnelUp)
            button.toolTip = statusLine.title
        }
    }

    @objc func toggleAutoStart() {
        autoStart.toggle()
        refreshUI()
    }

    @objc func quit() {
        if relay != nil {
            relay?.terminate()
            relay = nil
            runCapture(gnirehtetPath, ["stop"])  // wait for the phone's VPN to turn off
        }
        NSApp.terminate(nil)
    }

    func applicationWillTerminate(_ note: Notification) {
        relay?.terminate()
        updateSleepAssertion(keepAwake: false)
    }

    // MARK: - Helpers

    @discardableResult
    func runCapture(_ path: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "\(brewBin):/usr/bin:/bin"
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    func runQuiet(_ path: String, _ args: [String]) {
        DispatchQueue.global().async {
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "\(brewBin):/usr/bin:/bin"
            let p = Process()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = args
            p.environment = env
            p.standardOutput = Pipe()
            p.standardError = Pipe()
            try? p.run()
            p.waitUntilExit()
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
