import AppKit
import CoreGraphics
import Foundation

/// Pure motion rules for cursor mode: held directions move the pointer, accelerating with hold time.
struct CursorMotion: Equatable {
    static let tickInterval: TimeInterval = 1.0 / 60.0
    static let initialSpeed: Double = 3
    static let maximumSpeed: Double = 28
    static let accelerationDuration: TimeInterval = 1.2

    private(set) var heldDirections: [RemoteButton: TimeInterval] = [:]

    var isMoving: Bool { !heldDirections.isEmpty }

    mutating func press(_ button: RemoteButton, at time: TimeInterval) {
        guard button.isDirectional, heldDirections[button] == nil else { return }
        heldDirections[button] = time
    }

    mutating func release(_ button: RemoteButton) {
        heldDirections.removeValue(forKey: button)
    }

    mutating func releaseAll() {
        heldDirections.removeAll()
    }

    static func speed(heldFor duration: TimeInterval) -> Double {
        let progress = min(max(duration / accelerationDuration, 0), 1)
        return initialSpeed + (maximumSpeed - initialSpeed) * progress * progress
    }

    /// Pixel offset for one tick; opposite directions cancel out.
    func delta(at time: TimeInterval) -> CGVector {
        var dx = 0.0
        var dy = 0.0
        for (button, start) in heldDirections {
            let speed = Self.speed(heldFor: time - start)
            switch button {
            case .left: dx -= speed
            case .right: dx += speed
            case .up: dy -= speed
            case .down: dy += speed
            default: break
            }
        }
        return CGVector(dx: dx, dy: dy)
    }

    static func clamp(_ point: CGPoint, to bounds: CGRect) -> CGPoint {
        guard !bounds.isNull, !bounds.isEmpty else { return point }
        return CGPoint(
            x: min(max(point.x, bounds.minX), bounds.maxX - 1),
            y: min(max(point.y, bounds.minY), bounds.maxY - 1)
        )
    }
}

/// Lets the remote drive the mouse pointer: directions move, OK clicks, a long OK press
/// right-clicks, and holding OK while moving drags. Other buttons keep their mappings.
@MainActor
final class CursorModeController {
    enum MouseEvent: Equatable {
        case move(CGPoint, dragging: Bool)
        case leftDown(CGPoint)
        case leftUp(CGPoint)
        case rightClick(CGPoint)
    }

    /// What a held OK press has turned into so far.
    enum OKPress: Equatable {
        case idle
        case pending
        case dragging
        case rightClicked
    }

    static let claimedButtons: Set<RemoteButton> = [.up, .down, .left, .right, .ok]
    static let rightClickDelay: TimeInterval = 0.5

    private(set) var isActive = false
    private(set) var motion = CursorMotion()
    private(set) var okPress = OKPress.idle
    var isLeftButtonDown: Bool { okPress == .dragging }
    private var timer: Timer?
    private var rightClickWorkItem: DispatchWorkItem?

    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var cursorLocation: () -> CGPoint = { CGEvent(source: nil)?.location ?? .zero }
    var screenBounds: () -> CGRect = {
        NSScreen.screens.reduce(CGRect.null) { bounds, screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else {
                return bounds
            }
            return bounds.union(CGDisplayBounds(id))
        }
    }
    var post: (MouseEvent) -> Void = CursorModeController.postSystemEvent
    var announce: (Bool) -> Void = { active in
        NSSound(named: NSSound.Name(active ? "Tink" : "Pop"))?.play()
    }
    var startsTimer = true

    @discardableResult
    func toggle() -> Bool {
        setActive(!isActive, reason: "toggle")
        return true
    }

    func setActive(_ active: Bool, reason: String) {
        guard active != isActive else { return }
        if !active { releaseEverything() }
        isActive = active
        AppLogger.shared.write("CURSOR MODE active=\(active) reason=\(reason)")
        announce(active)
    }

    func claims(_ button: RemoteButton) -> Bool {
        isActive && Self.claimedButtons.contains(button)
    }

    func handle(_ button: RemoteButton, phase: RemoteButtonPhase) -> Bool {
        guard isActive else {
            // A release may arrive after the mode was turned off mid-press.
            return false
        }
        guard Self.claimedButtons.contains(button) else { return false }
        switch (button, phase) {
        case (.ok, .press):
            guard okPress == .idle else { return true }
            okPress = .pending
            scheduleRightClick()
        case (.ok, .release):
            cancelRightClick()
            let location = cursorLocation()
            switch okPress {
            case .pending:
                post(.leftDown(location))
                post(.leftUp(location))
            case .dragging:
                post(.leftUp(location))
            case .idle, .rightClicked:
                break
            }
            okPress = .idle
        case (_, .press):
            if okPress == .pending {
                cancelRightClick()
                okPress = .dragging
                post(.leftDown(cursorLocation()))
            }
            motion.press(button, at: now())
            step()
            startTimerIfNeeded()
        case (_, .release):
            motion.release(button)
            if !motion.isMoving { stopTimer() }
        }
        return true
    }

    func reset() {
        releaseEverything()
    }

    /// OK has been held without moving long enough to count as a right click.
    func rightClickDelayElapsed() {
        rightClickWorkItem = nil
        guard isActive, okPress == .pending else { return }
        okPress = .rightClicked
        post(.rightClick(cursorLocation()))
    }

    /// Advances the pointer by one tick of held-direction motion.
    func step() {
        guard isActive, motion.isMoving else { return }
        let delta = motion.delta(at: now())
        guard delta.dx != 0 || delta.dy != 0 else { return }
        let current = cursorLocation()
        let target = CursorMotion.clamp(
            CGPoint(x: current.x + delta.dx, y: current.y + delta.dy),
            to: screenBounds()
        )
        post(.move(target, dragging: isLeftButtonDown))
    }

    private func releaseEverything() {
        motion.releaseAll()
        stopTimer()
        cancelRightClick()
        if okPress == .dragging {
            post(.leftUp(cursorLocation()))
        }
        okPress = .idle
    }

    private func scheduleRightClick() {
        guard startsTimer else { return }
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.rightClickDelayElapsed() }
        }
        rightClickWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.rightClickDelay, execute: item)
    }

    private func cancelRightClick() {
        rightClickWorkItem?.cancel()
        rightClickWorkItem = nil
    }

    private func startTimerIfNeeded() {
        guard startsTimer, timer == nil else { return }
        let timer = Timer(timeInterval: CursorMotion.tickInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.step() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private static func postSystemEvent(_ event: MouseEvent) {
        let source = CGEventSource(stateID: .hidSystemState)
        func send(_ type: CGEventType, _ point: CGPoint, _ button: CGMouseButton) {
            CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: button)?
                .post(tap: .cghidEventTap)
        }
        switch event {
        case let .move(point, dragging):
            send(dragging ? .leftMouseDragged : .mouseMoved, point, .left)
        case let .leftDown(point):
            send(.leftMouseDown, point, .left)
        case let .leftUp(point):
            send(.leftMouseUp, point, .left)
        case let .rightClick(point):
            send(.rightMouseDown, point, .right)
            send(.rightMouseUp, point, .right)
        }
    }
}
