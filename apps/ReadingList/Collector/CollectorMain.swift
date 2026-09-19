import Foundation
import AppKit
@main struct CollectorMain {
    static func main() async {
        // WebKit extraction needs AppKit services but the collector never owns a window.
        NSApplication.shared.setActivationPolicy(.prohibited)
        let options = LaunchOptions()
        let service = ReadingService(options: options)
        do {
            let server = try SocketServer(root: options.root, service: service)
            server.start()
            let observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) { _ in Task { await service.tick() } }
            withExtendedLifetime(observer) { }
            // Continuous task lifetime retains server lock and timer independently of the Mac window.
            while true {
                await service.tick()
                try? await Task.sleep(for: .seconds(300))
                withExtendedLifetime(server) { }
            }
        } catch { exit(1) }
    }
}
