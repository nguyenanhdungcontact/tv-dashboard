import WatchKit

/// Keeps the countdown on screen while the wrist is down or the watch is covered; without it watchOS goes back to the
/// watch face. The system allows an hour at a time, and a new hour can only be asked for while the app is in use.
@MainActor
final class StayOpen: NSObject, WKExtendedRuntimeSessionDelegate {
    private var session: WKExtendedRuntimeSession?
    /// Being ended. Only one may exist, so the next one waits until the system has confirmed the end.
    private var ending: WKExtendedRuntimeSession?

    /// Call when the timer changes and whenever the app becomes active.
    func update(running: Bool) {
        guard running else {
            end()
            return
        }
        guard ending == nil, WKApplication.shared().applicationState == .active else { return }
        if let session, session.state != .invalid {
            // Renew early when the hour will not reach the end, so a 90-minute session gets its full time.
            guard let limit = session.expirationDate, limit.timeIntervalSinceNow < 30 * 60,
                  let end = FocusTimer.current.end, limit < end else { return }
            self.end()
            return
        }
        let next = WKExtendedRuntimeSession()
        next.delegate = self
        next.start()
        session = next
    }

    private func end() {
        if let session, session.state == .running { ending = session; session.invalidate() }
        session = nil
    }

    nonisolated func extendedRuntimeSessionDidStart(_ session: WKExtendedRuntimeSession) {
        #if targetEnvironment(simulator)
        NSLog("[focus] stays open until %@", "\(String(describing: session.expirationDate)), now \(Date.now)")
        #endif
    }
    nonisolated func extendedRuntimeSessionWillExpire(_ session: WKExtendedRuntimeSession) {}
    nonisolated func extendedRuntimeSession(_ session: WKExtendedRuntimeSession,
                                            didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason, error: Error?) {
        #if targetEnvironment(simulator)
        NSLog("[focus] no longer stays open: reason %d %@", reason.rawValue, "\(String(describing: error))")
        #endif
        let ended = ObjectIdentifier(session)
        Task { @MainActor in
            guard let ending, ObjectIdentifier(ending) == ended else { return }
            self.ending = nil
            update(running: FocusTimer.current.running)
        }
    }
}
