// Capot — garde le Mac éveillé capot fermé (macOS 13+).
// Principe : `pmset -a disablesleep 1` empêche la mise en veille à la fermeture
// de l'écran ; une assertion IOKit empêche en plus la veille d'inactivité.
// Une règle sudoers limitée à ces deux commandes pmset évite de redemander le
// mot de passe à chaque bascule (installée une seule fois, avec confirmation).

import Cocoa
import IOKit.ps
import IOKit.pwr_mgt

let pmset = "/usr/bin/pmset"
let sudoersFile = "/etc/sudoers.d/capot"
let agentLabel = "local.capot"
let agentPath = NSHomeDirectory() + "/Library/LaunchAgents/\(agentLabel).plist"

@discardableResult
func run(_ path: String, _ args: [String]) -> (status: Int32, out: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    do { try p.run() } catch { return (-1, "\(error)") }
    p.waitUntilExit()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
}

/// Batterie : (pourcentage, sur secteur ?) — nil si pas de batterie.
func batteryState() -> (percent: Int, onAC: Bool)? {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
          let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
    else { return nil }
    for ps in list {
        guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
              let cur = d[kIOPSCurrentCapacityKey] as? Int,
              let max = d[kIOPSMaxCapacityKey] as? Int, max > 0
        else { continue }
        let onAC = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
        return (cur * 100 / max, onAC)
    }
    return nil
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var active = false
    private var endDate: Date?
    private var tick: Timer?
    private var assertion: IOPMAssertionID = 0
    private var lastMessage: String?
    private let defaults = UserDefaults.standard

    private var batteryThreshold: Int {
        get { defaults.object(forKey: "batteryThreshold") as? Int ?? 15 }
        set { defaults.set(newValue, forKey: "batteryThreshold") }
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // Resynchronise si une session précédente a laissé disablesleep à 1.
        active = run(pmset, ["-g"]).out.range(of: #"SleepDisabled\s+1"#, options: .regularExpression) != nil
        if active { takeAssertion() }
        tick = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.check() }
        refresh()
    }

    func applicationWillTerminate(_ n: Notification) {
        if active { setSleepDisabled(false, interactive: false) }
        releaseAssertion()
    }

    // MARK: - Veille

    private func sudoReady() -> Bool { FileManager.default.fileExists(atPath: sudoersFile) }

    /// Installe la règle sudoers (une fois) via la fenêtre d'administration macOS.
    private func installSudoers() -> Bool {
        let alert = NSAlert()
        alert.messageText = "Autorisation à installer (une seule fois)"
        alert.informativeText = "Capot a besoin d'exécuter « pmset -a disablesleep 0/1 » en administrateur. "
            + "Une règle limitée à ces deux commandes sera ajoutée dans \(sudoersFile), "
            + "pour ne plus demander le mot de passe ensuite."
        alert.addButton(withTitle: "Installer")
        alert.addButton(withTitle: "Annuler")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return false }

        let user = NSUserName()
        let rule = "\(user) ALL=(root) NOPASSWD: \(pmset) -a disablesleep 1, \(pmset) -a disablesleep 0"
        let shell = "t=$(mktemp) && printf '%s\\n' '\(rule)' > $t && /usr/sbin/visudo -cf $t "
            + "&& /usr/bin/install -m 0440 -o root -g wheel $t \(sudoersFile); r=$?; rm -f $t; exit $r"
        let escaped = shell.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let res = run("/usr/bin/osascript", ["-e", "do shell script \"\(escaped)\" with administrator privileges"])
        return res.status == 0 && sudoReady()
    }

    @discardableResult
    private func setSleepDisabled(_ on: Bool, interactive: Bool) -> Bool {
        if !sudoReady() {
            guard interactive, installSudoers() else { return false }
        }
        return run("/usr/bin/sudo", ["-n", pmset, "-a", "disablesleep", on ? "1" : "0"]).status == 0
    }

    private func takeAssertion() {
        guard assertion == 0 else { return }
        IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleSystemSleep as CFString,
                                    IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                    "Capot : travail capot fermé" as CFString, &assertion)
    }

    private func releaseAssertion() {
        if assertion != 0 { IOPMAssertionRelease(assertion); assertion = 0 }
    }

    private func activate(for duration: TimeInterval?) {
        if !active {
            guard setSleepDisabled(true, interactive: true) else {
                lastMessage = "Échec de l'activation (autorisation absente ?)"
                refresh(); return
            }
            active = true
            takeAssertion()
        }
        endDate = duration.map { Date().addingTimeInterval($0) }
        lastMessage = nil
        refresh()
    }

    private func deactivate(reason: String? = nil) {
        if active { setSleepDisabled(false, interactive: true) }
        active = false
        endDate = nil
        releaseAssertion()
        lastMessage = reason
        refresh()
        if let reason = reason {
            run("/usr/bin/osascript", ["-e", "display notification \"\(reason)\" with title \"Capot\""])
        }
    }

    private func check() {
        guard active else { refresh(); return }
        if let end = endDate, Date() >= end {
            deactivate(reason: "Durée écoulée : veille normale rétablie.")
        } else if let b = batteryState(), !b.onAC, b.percent <= batteryThreshold {
            deactivate(reason: "Batterie à \(b.percent) % : veille normale rétablie.")
        } else {
            refresh()
        }
    }

    // MARK: - Démarrage automatique (LaunchAgent)

    private var launchAtLogin: Bool { FileManager.default.fileExists(atPath: agentPath) }

    @objc private func toggleLaunchAtLogin() {
        if launchAtLogin {
            try? FileManager.default.removeItem(atPath: agentPath)
        } else {
            let exe = Bundle.main.executablePath ?? CommandLine.arguments[0]
            let plist: [String: Any] = ["Label": agentLabel, "ProgramArguments": [exe], "RunAtLoad": true]
            try? FileManager.default.createDirectory(atPath: (agentPath as NSString).deletingLastPathComponent,
                                                     withIntermediateDirectories: true)
            (plist as NSDictionary).write(toFile: agentPath, atomically: true)
        }
        refresh()
    }

    // MARK: - Menu

    @objc private func startIndefinite() { activate(for: nil) }
    @objc private func startTimed(_ s: NSMenuItem) { activate(for: TimeInterval(s.tag) * 60) }
    @objc private func stop() { deactivate() }
    @objc private func setThreshold(_ s: NSMenuItem) { batteryThreshold = s.tag; refresh() }
    @objc private func quit() { NSApp.terminate(nil) }

    private func item(_ title: String, _ action: Selector?, tag: Int = 0, on: Bool = false) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self; i.tag = tag; i.state = on ? .on : .off
        if action == nil { i.isEnabled = false }
        return i
    }

    private func refresh() {
        if let button = statusItem.button {
            let symbol = active ? "cup.and.saucer.fill" : "moon.zzz"
            if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "Capot") {
                img.isTemplate = true
                button.image = img; button.title = ""
            } else {
                button.image = nil; button.title = active ? "☕︎" : "☾"
            }
        }

        let menu = NSMenu()
        if active {
            var status = "Actif : le Mac reste éveillé capot fermé"
            if let end = endDate {
                let mins = max(0, Int(end.timeIntervalSinceNow / 60))
                status += " (encore \(mins / 60) h \(String(format: "%02d", mins % 60)))"
            }
            menu.addItem(item(status, nil))
            menu.addItem(item("Désactiver", #selector(stop)))
        } else {
            menu.addItem(item("Inactif : veille normale", nil))
        }
        if let msg = lastMessage { menu.addItem(item(msg, nil)) }
        menu.addItem(.separator())

        menu.addItem(item(active ? "Prolonger sans limite" : "Activer sans limite", #selector(startIndefinite)))
        for (label, minutes) in [("30 min", 30), ("1 h", 60), ("2 h", 120), ("4 h", 240), ("8 h", 480)] {
            menu.addItem(item((active ? "Fixer à " : "Activer pour ") + label, #selector(startTimed(_:)), tag: minutes))
        }
        menu.addItem(.separator())

        let thr = NSMenuItem(title: "Couper sur batterie sous…", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for v in [0, 10, 15, 20, 30] {
            sub.addItem(item(v == 0 ? "Jamais" : "\(v) %", #selector(setThreshold(_:)), tag: v, on: v == batteryThreshold))
        }
        thr.submenu = sub
        menu.addItem(thr)
        if let b = batteryState() {
            menu.addItem(item("Batterie : \(b.percent) %" + (b.onAC ? " (secteur)" : ""), nil))
        }
        menu.addItem(item("Ouvrir au démarrage de session", #selector(toggleLaunchAtLogin), on: launchAtLogin))
        menu.addItem(.separator())
        menu.addItem(item("Quitter (rétablit la veille)", #selector(quit)))
        statusItem.menu = menu
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
