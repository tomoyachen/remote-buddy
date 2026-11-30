import CoreGraphics
import Foundation
import Testing
@testable import RemoteBuddy

@Suite("Cursor mode")
@MainActor
struct CursorModeTests {
    @MainActor
    private final class Harness {
        var time: TimeInterval = 100
        var location = CGPoint(x: 500, y: 400)
        var events: [CursorModeController.MouseEvent] = []
        let controller = CursorModeController()

        init(bounds: CGRect = CGRect(x: 0, y: 0, width: 1000, height: 800)) {
            controller.startsTimer = false
            controller.announce = { _ in }
            controller.now = { [unowned self] in self.time }
            controller.cursorLocation = { [unowned self] in self.location }
            controller.screenBounds = { bounds }
            controller.post = { [unowned self] event in
                self.events.append(event)
                if case let .move(point, _) = event { self.location = point }
            }
        }
    }

    @Test func speedAcceleratesFromInitialToMaximum() {
        #expect(CursorMotion.speed(heldFor: 0) == CursorMotion.initialSpeed)
        #expect(CursorMotion.speed(heldFor: CursorMotion.accelerationDuration / 2) > CursorMotion.initialSpeed)
        #expect(CursorMotion.speed(heldFor: 10) == CursorMotion.maximumSpeed)
    }

    @Test func oppositeDirectionsCancelAndNonDirectionsAreIgnored() {
        var motion = CursorMotion()
        motion.press(.left, at: 0)
        motion.press(.right, at: 0)
        motion.press(.ok, at: 0)
        #expect(motion.delta(at: 0.5) == CGVector(dx: 0, dy: 0))
        motion.release(.right)
        #expect(motion.delta(at: 0) == CGVector(dx: -CursorMotion.initialSpeed, dy: 0))
    }

    @Test func pointIsClampedToScreenBounds() {
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 50)
        #expect(CursorMotion.clamp(CGPoint(x: -5, y: 80), to: bounds) == CGPoint(x: 0, y: 49))
    }

    @Test func inactiveModeClaimsNothing() {
        let harness = Harness()
        #expect(!harness.controller.claims(.up))
        #expect(!harness.controller.handle(.up, phase: .press))
        #expect(harness.events.isEmpty)
    }

    @Test func activeModeClaimsOnlyPointerButtons() {
        let harness = Harness()
        harness.controller.toggle()
        #expect(harness.controller.claims(.down))
        #expect(harness.controller.claims(.ok))
        #expect(!harness.controller.claims(.back))
        #expect(!harness.controller.claims(.home))
        #expect(!harness.controller.claims(.input))
        #expect(!harness.controller.handle(.home, phase: .press))
    }

    @Test func heldDirectionMovesPointerAndStopsOnRelease() {
        let harness = Harness()
        harness.controller.toggle()
        #expect(harness.controller.handle(.right, phase: .press))
        #expect(harness.events == [.move(CGPoint(x: 503, y: 400), dragging: false)])
        harness.time += 2
        harness.controller.step()
        #expect(harness.location == CGPoint(x: 503 + CursorMotion.maximumSpeed, y: 400))
        #expect(harness.controller.handle(.right, phase: .release))
        let count = harness.events.count
        harness.controller.step()
        #expect(harness.events.count == count)
    }

    @Test func shortOKPressIsALeftClick() {
        let harness = Harness()
        harness.controller.toggle()
        _ = harness.controller.handle(.ok, phase: .press)
        #expect(harness.events.isEmpty)
        _ = harness.controller.handle(.ok, phase: .release)
        #expect(harness.events == [.leftDown(CGPoint(x: 500, y: 400)), .leftUp(CGPoint(x: 500, y: 400))])
        #expect(harness.controller.okPress == .idle)
    }

    @Test func longOKPressIsARightClickWithoutLeftClick() {
        let harness = Harness()
        harness.controller.toggle()
        _ = harness.controller.handle(.ok, phase: .press)
        harness.controller.rightClickDelayElapsed()
        _ = harness.controller.handle(.ok, phase: .release)
        #expect(harness.events == [.rightClick(CGPoint(x: 500, y: 400))])
    }

    @Test func movingWhileHoldingOKDragsAndCancelsRightClick() {
        let harness = Harness()
        harness.controller.toggle()
        _ = harness.controller.handle(.ok, phase: .press)
        _ = harness.controller.handle(.down, phase: .press)
        harness.controller.rightClickDelayElapsed()
        _ = harness.controller.handle(.down, phase: .release)
        _ = harness.controller.handle(.ok, phase: .release)
        #expect(harness.events == [
            .leftDown(CGPoint(x: 500, y: 400)),
            .move(CGPoint(x: 500, y: 403), dragging: true),
            .leftUp(CGPoint(x: 500, y: 403)),
        ])
    }

    @Test func turningOffReleasesHeldLeftButton() {
        let harness = Harness()
        harness.controller.toggle()
        _ = harness.controller.handle(.ok, phase: .press)
        _ = harness.controller.handle(.right, phase: .press)
        harness.controller.toggle()
        #expect(!harness.controller.isActive)
        #expect(!harness.controller.isLeftButtonDown)
        #expect(harness.events.last == .leftUp(CGPoint(x: 503, y: 400)))
    }

    @Test func turningOffWhilePendingPostsNothing() {
        let harness = Harness()
        harness.controller.toggle()
        _ = harness.controller.handle(.ok, phase: .press)
        harness.controller.toggle()
        harness.controller.rightClickDelayElapsed()
        #expect(harness.events.isEmpty)
    }

    @Test func toggleActionIsAppInternalSystemAction() {
        #expect(ButtonAction.toggleCursorMode.isAppInternal)
        #expect(ButtonAction.toggleCursorMode.category == .systemAndMedia)
        #expect(!ButtonAction.toggleCursorMode.requiresNonSecureInput)
    }
}
