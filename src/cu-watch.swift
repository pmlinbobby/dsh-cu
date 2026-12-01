// cu-watch · 右上角浮窗，显示 cu 最近一次操作的画面
// 用法: cu-watch [--frame /tmp/cu-watch/frame.png] [--idle 6] [--w 420] [--h 280]
// 由 cu 在每次动作后唤醒；空闲 idle 秒后自动淡出退出。
import Cocoa

let args = CommandLine.arguments
func arg(_ name: String, _ def: String) -> String {
    if let i = args.firstIndex(of: name), i + 1 < args.count { return args[i + 1] }
    return def
}
let framePath = arg("--frame", "/tmp/cu-watch/frame.png")
let idleSeconds = Double(arg("--idle", "6")) ?? 6
let winW = Double(arg("--w", "440")) ?? 440
let winH = Double(arg("--h", "300")) ?? 300

final class Watcher: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var view: NSImageView!
    var lastMtime = Date.distantPast
    var lastChange = Date()
    var closing = false

    func dbg(_ m: String) {
        FileHandle.standardError.write((m + "\n").data(using: .utf8)!)
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        dbg("[cu-watch] didFinishLaunching")
        let mouse = NSEvent.mouseLocation
        let target = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.screens.first
        guard let screen = target else { dbg("[cu-watch] no screen"); NSApp.terminate(nil); return }
        dbg("[cu-watch] screen frame=\(screen.frame) visible=\(screen.visibleFrame) screens=\(NSScreen.screens.count)")
        let vf = screen.visibleFrame
        let rect = NSRect(x: vf.maxX - winW - 16, y: vf.maxY - winH - 16, width: winW, height: winH)

        window = NSWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .floating
        window.hasShadow = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.ignoresMouseEvents = true

        let container = NSView(frame: NSRect(x: 0, y: 0, width: winW, height: winH))
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor(calibratedWhite: 0.08, alpha: 0.92).cgColor
        container.layer?.cornerRadius = 12
        container.layer?.borderWidth = 1
        container.layer?.borderColor = NSColor(calibratedWhite: 1, alpha: 0.12).cgColor
        container.layer?.masksToBounds = true

        view = NSImageView(frame: container.bounds)
        view.imageScaling = .scaleProportionallyUpOrDown
        view.autoresizingMask = [.width, .height]
        container.addSubview(view)
        window.contentView = container

        loadFrame()
        window.alphaValue = 1
        window.orderFrontRegardless()
        dbg("[cu-watch] window frame=\(window.frame) visible=\(window.isVisible) level=\(window.level.rawValue)")

        Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
    }

    func loadFrame() {
        guard let img = NSImage(contentsOfFile: framePath) else { return }
        view.image = img
    }

    func tick() {
        guard !closing else { return }
        let attrs = try? FileManager.default.attributesOfItem(atPath: framePath)
        if let m = attrs?[.modificationDate] as? Date, m != lastMtime {
            lastMtime = m
            lastChange = Date()
            loadFrame()
        }
        if Date().timeIntervalSince(lastChange) > idleSeconds {
            close()
        }
    }

    func close() {
        closing = true
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            window.animator().alphaValue = 0
        }, completionHandler: {
            NSApp.terminate(nil)
        })
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let watcher = Watcher()
app.delegate = watcher
app.run()
