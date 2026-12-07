// PhoneShare — menu-bar app that shares the Mac's internet to an Android phone over USB
// using gnirehtet (reverse tethering via adb + Android VpnService).
//
// Safety model:
//   • The gnirehtet relay only listens on 127.0.0.1, so nothing on the network can use it.
//   • A phone gets internet only after it is approved: a phone never seen before needs an
//     explicit "Allow" plus the Mac's password / Touch ID, and (by default) every plug-in of a
//     trusted phone asks for the password / Touch ID again.
//   • Until a phone is approved, its adb reverse tunnel to the relay is removed, so a VPN left
//     running on the phone from an earlier session can't reach the relay.

import Cocoa
import IOKit.pwr_mgt
import LocalAuthentication

// Homebrew lives in /opt/homebrew on Apple silicon and /usr/local on Intel Macs.
let brewBin = ["/opt/homebrew/bin", "/usr/local/bin"].first {
    FileManager.default.isExecutableFile(atPath: "\($0)/gnirehtet")
} ?? "/opt/homebrew/bin"
let gnirehtetPath = "\(brewBin)/gnirehtet"
let adbPath = "\(brewBin)/adb"
let gnirehtetPackage = "com.genymobile.gnirehtet"

struct Phone { let serial: String; let model: String; let authorized: Bool }

enum Approval { case pending, approved, declined }

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var statusItem: NSStatusItem!
    var relay: Process?
    var phones: [Phone] = []                 // phones adb currently sees
    var approval: [String: Approval] = [:]    // per serial, for the current plug-in only
    var prompting = false
    var tunnelUp = false
    var pollTimer: Timer?
    var sleepAssertion: IOPMAssertionID = 0   // 0 = not holding one

    let menu = NSMenu()

    // MARK: Settings

    var autoStart: Bool {
        get { UserDefaults.standard.object(forKey: "autoStart") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "autoStart") }
    }
    /// Ask for the Mac password / Touch ID every time a trusted phone is plugged in.
    var askEveryTime: Bool {
        get { UserDefaults.standard.object(forKey: "askEveryTime") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "askEveryTime") }
    }
    /// Phones the owner has approved before: serial → model name.
    var trustedPhones: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "trustedPhones") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "trustedPhones") }
    }

    var sharing: Bool { relay != nil }
    var approvedConnected: [Phone] { phones.filter { $0.authorized && approval[$0.serial] == .approved } }

    // MARK: Launch

    func applicationDidFinishLaunching(_ note: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu.delegate = self
        statusItem.menu = menu

        guard FileManager.default.isExecutableFile(atPath: gnirehtetPath),
              FileManager.default.isExecutableFile(atPath: adbPath) else {
            refreshUI(error: "gnirehtet or adb not installed (see README)")
            return
        }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.pollPhones() }
        if autoStart { startSharing() }
        pollPhones()
        refreshUI()
    }

    // MARK: Sharing on/off

    @objc func toggleSharing() {
        if sharing { stopSharing() } else { startSharing() }
    }

    func startSharing() {
        guard relay == nil else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: gnirehtetPath)
        // Relay only: phones are started one by one, after they are approved.
        p.arguments = ["relay"]
        p.environment = toolEnv()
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
            refreshUI(error: "Could not start: \(error.localizedDescription)")
            return
        }
        // Every phone has to be approved again after sharing is switched on.
        approval.removeAll()
        refreshUI()
        pollPhones()
    }

    func stopSharing(wait: Bool = false) {
        relay?.terminate()
        relay = nil
        tunnelUp = false
        let serials = phones.filter { $0.authorized }.map { $0.serial }
        approval.removeAll()
        let work = {
            for s in serials { self.cutOff(serial: s) }
        }
        if wait { work() } else { DispatchQueue.global().async(execute: work) }
        refreshUI()
    }

    /// Turn the VPN off on the phone and remove its tunnel to the relay.
    func cutOff(serial: String) {
        runCapture(gnirehtetPath, ["stop", serial])
        runCapture(adbPath, ["-s", serial, "reverse", "--remove", "localabstract:gnirehtet"])
    }

    func handleLog(_ text: String) {
        if text.contains("Client #") && text.contains("connected") && !text.contains("disconnected") { tunnelUp = true }
        if text.contains("disconnected") { tunnelUp = false }
        refreshUI()
    }

    // MARK: Phone detection & approval

    func pollPhones() {
        DispatchQueue.global(qos: .utility).async {
            let out = self.runCapture(adbPath, ["devices", "-l"])
            var found: [Phone] = []
            for line in out.split(separator: "\n").dropFirst() {
                let parts = line.split(separator: " ", omittingEmptySubsequences: true)
                guard parts.count >= 2 else { continue }
                let serial = String(parts[0])
                let state = String(parts[1])
                let model = parts.first { $0.hasPrefix("model:") }
                    .map { String($0.dropFirst(6)).replacingOccurrences(of: "_", with: " ") } ?? "Android phone"
                if state == "device" || state == "unauthorized" {
                    found.append(Phone(serial: serial, model: model, authorized: state == "device"))
                }
            }
            DispatchQueue.main.async { self.phonesChanged(found) }
        }
    }

    func phonesChanged(_ found: [Phone]) {
        let present = Set(found.map { $0.serial })
        // Unplugged phones must be approved again next time.
        for serial in approval.keys where !present.contains(serial) { approval[serial] = nil }
        phones = found
        if approvedConnected.isEmpty { tunnelUp = false }

        if sharing && !prompting,
           let next = phones.first(where: { $0.authorized && approval[$0.serial] == nil }) {
            approval[next.serial] = .pending
            // Make sure the phone can't use the relay before it is approved.
            DispatchQueue.global().async {
                self.runCapture(adbPath, ["-s", next.serial, "reverse", "--remove", "localabstract:gnirehtet"])
                DispatchQueue.main.async { self.askToApprove(next) }
            }
        }
        refreshUI()
    }

    func askToApprove(_ phone: Phone) {
        guard sharing, phones.contains(where: { $0.serial == phone.serial }) else {
            approval[phone.serial] = nil
            return
        }
        prompting = true
        let isTrusted = trustedPhones[phone.serial] != nil

        if !isTrusted {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Share your Mac's internet with a new phone?"
            alert.informativeText = """
            \(phone.model) (serial \(phone.serial)) is plugged in and has never been allowed before.

            Only allow phones that you own. Everything this phone does online will go through your Mac's connection.
            """
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Allow and Trust")
            alert.addButton(withTitle: "Don't Allow")
            if alert.runModal() != .alertFirstButtonReturn {
                finishApproval(phone, approved: false)
                return
            }
        } else if !askEveryTime {
            finishApproval(phone, approved: true)
            return
        }

        authenticate(reason: "share your Mac's internet with \(phone.model)") { ok in
            if ok && !isTrusted {
                var t = self.trustedPhones
                t[phone.serial] = phone.model
                self.trustedPhones = t
            }
            self.finishApproval(phone, approved: ok)
        }
    }

    func finishApproval(_ phone: Phone, approved: Bool) {
        prompting = false
        guard sharing, phones.contains(where: { $0.serial == phone.serial }) else {
            approval[phone.serial] = nil
            refreshUI()
            return
        }
        approval[phone.serial] = approved ? .approved : .declined
        refreshUI()
        let serial = phone.serial
        DispatchQueue.global().async {
            if approved {
                let pkgs = self.runCapture(adbPath, ["-s", serial, "shell", "pm", "list", "packages", gnirehtetPackage])
                if !pkgs.contains(gnirehtetPackage) { self.runCapture(gnirehtetPath, ["install", serial]) }
                self.runCapture(gnirehtetPath, ["start", serial])
                self.runCapture(gnirehtetPath, ["tunnel", serial])
            } else {
                self.cutOff(serial: serial)
            }
            DispatchQueue.main.async { self.pollPhones() }
        }
    }

    /// Mac login password or Touch ID.
    func authenticate(reason: String, completion: @escaping (Bool) -> Void) {
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else {
            DispatchQueue.main.async { completion(false) }
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, _ in
            DispatchQueue.main.async { completion(ok) }
        }
    }

    // MARK: Menu actions

    @objc func retryPhone(_ sender: NSMenuItem) {
        guard let serial = sender.representedObject as? String,
              let phone = phones.first(where: { $0.serial == serial }), !prompting else { return }
        approval[serial] = .pending
        askToApprove(phone)
    }

    @objc func toggleAutoStart() {
        autoStart.toggle()
        refreshUI()
    }

    @objc func toggleAskEveryTime() {
        if askEveryTime {
            // Turning a safety check off needs the owner's password.
            authenticate(reason: "stop asking for your password when a trusted phone is plugged in") { ok in
                if ok { self.askEveryTime = false }
                self.refreshUI()
            }
        } else {
            askEveryTime = true
            refreshUI()
        }
    }

    @objc func forgetPhone(_ sender: NSMenuItem) {
        guard let serial = sender.representedObject as? String else { return }
        var t = trustedPhones
        t[serial] = nil
        trustedPhones = t
        if approval[serial] == .approved {
            approval[serial] = .declined
            DispatchQueue.global().async { self.cutOff(serial: serial) }
        }
        refreshUI()
    }

    @objc func forgetAllPhones() {
        trustedPhones = [:]
        stopSharing()
        refreshUI()
    }

    @objc func quit() {
        if sharing { stopSharing(wait: true) }
        NSApp.terminate(nil)
    }

    func applicationWillTerminate(_ note: Notification) {
        relay?.terminate()
        updateSleepAssertion(keepAwake: false)
    }

    // MARK: Keep awake

    /// While a phone is using the Mac's internet, stop the Mac from idle-sleeping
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

    // MARK: UI

    func menuWillOpen(_ menu: NSMenu) { refreshUI() }

    func info(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    func action(_ title: String, _ sel: Selector, key: String = "", on: Bool? = nil, object: Any? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        item.target = self
        item.representedObject = object
        if let on = on { item.state = on ? .on : .off }
        return item
    }

    func refreshUI(error: String? = nil) {
        let active = sharing && !approvedConnected.isEmpty
        let keepAwake = active
        updateSleepAssertion(keepAwake: keepAwake)

        let status: String
        let symbol: String
        if let error = error {
            status = error; symbol = "exclamationmark.triangle"
        } else if active && tunnelUp {
            status = "Sharing Mac internet to phone"; symbol = "iphone.radiowaves.left.and.right"
        } else if active {
            status = "Connecting to phone…"; symbol = "iphone.radiowaves.left.and.right"
        } else if sharing {
            status = "Sharing on — waiting for an approved phone"; symbol = "iphone"
        } else {
            status = "Sharing off"; symbol = "iphone.slash"
        }

        menu.removeAllItems()
        menu.addItem(info(status))
        if phones.isEmpty {
            menu.addItem(info("Phone: not plugged in"))
        }
        for phone in phones {
            let state: String
            if !phone.authorized {
                state = "tap “Allow USB debugging” on the phone"
            } else {
                switch approval[phone.serial] {
                case .approved?: state = "allowed"
                case .pending?: state = "waiting for your approval"
                case .declined?: state = "not allowed"
                case nil: state = sharing ? "checking…" : "connected"
                }
            }
            menu.addItem(info("\(phone.model): \(state)"))
            if sharing && phone.authorized && approval[phone.serial] == .declined {
                menu.addItem(action("Share With \(phone.model)…", #selector(retryPhone(_:)), object: phone.serial))
            }
        }
        menu.addItem(info(keepAwake ? "Mac stays awake (screen can turn off)" : "Mac can sleep normally"))
        menu.addItem(.separator())
        if error == nil {
            menu.addItem(action(sharing ? "Stop Sharing" : "Start Sharing", #selector(toggleSharing), key: "s"))
        }
        menu.addItem(.separator())

        let security = NSMenuItem(title: "Security", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        sub.addItem(action("Ask for Password Each Time a Phone Is Plugged In", #selector(toggleAskEveryTime), on: askEveryTime))
        sub.addItem(.separator())
        let trusted = trustedPhones
        sub.addItem(info(trusted.isEmpty ? "No trusted phones yet" : "Trusted phones (click to forget):"))
        for (serial, model) in trusted.sorted(by: { $0.value < $1.value }) {
            sub.addItem(action("  \(model)  (\(serial))", #selector(forgetPhone(_:)), object: serial))
        }
        if !trusted.isEmpty {
            sub.addItem(action("Forget All Phones", #selector(forgetAllPhones)))
        }
        security.submenu = sub
        menu.addItem(security)

        menu.addItem(action("Start Sharing When App Opens", #selector(toggleAutoStart), on: autoStart))
        menu.addItem(action("Quit PhoneShare", #selector(quit), key: "q"))

        if let button = statusItem.button {
            let img = NSImage(systemSymbolName: symbol, accessibilityDescription: status)
                ?? NSImage(systemSymbolName: "iphone", accessibilityDescription: nil)
            img?.isTemplate = true
            button.image = img
            button.appearsDisabled = !(active && tunnelUp)
            button.toolTip = status
        }
    }

    // MARK: Helpers

    func toolEnv() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "\(brewBin):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        return env
    }

    @discardableResult
    func runCapture(_ path: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.environment = toolEnv()
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
