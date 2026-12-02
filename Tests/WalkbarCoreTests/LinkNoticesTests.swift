import Testing
@testable import WalkbarCore

private let start = Instant(milliseconds: 1_796_029_200_000)

private func at(_ second: Int) -> Instant {
    start.adding(seconds: second)
}

private func connectedAndNotified() -> LinkNotices {
    var notices = LinkNotices()
    _ = notices.linkChanged(up: true, now: at(0))
    _ = notices.due(now: at(5))
    return notices
}

@Suite struct LinkNoticesTests {
    @Test func aConnectIsNotifiedOnceAfterFiveSeconds() {
        var notices = LinkNotices()
        #expect(notices.linkChanged(up: true, now: at(0)) == true)
        #expect(notices.due(now: Instant(milliseconds: start.milliseconds + 4900)) == nil)
        #expect(notices.due(now: at(5)) == .connected)
        #expect(notices.due(now: at(6)) == nil)
    }

    @Test func aDisconnectWithNoLinkBeforeIsNotNotified() {
        var notices = LinkNotices()
        #expect(notices.linkChanged(up: false, now: at(0)) == false)
        #expect(notices.due(now: at(10)) == nil)
        #expect(notices.linkChanged(up: true, now: at(20)) == true)
        #expect(notices.due(now: at(25)) == .connected)
    }

    @Test func aConnectLostWithinFiveSecondsIsNotNotified() {
        var notices = LinkNotices()
        _ = notices.linkChanged(up: true, now: at(0))
        #expect(notices.linkChanged(up: false, now: at(3)) == true)
        #expect(notices.due(now: at(5)) == nil)
        #expect(notices.due(now: at(10)) == nil)
    }

    @Test func aDropAndReconnectWithinFiveSecondsIsNotNotified() {
        var notices = connectedAndNotified()
        #expect(notices.linkChanged(up: false, now: at(20)) == true)
        #expect(notices.linkChanged(up: true, now: at(22)) == true)
        #expect(notices.due(now: at(30)) == nil)
    }

    @Test func aDisconnectAndAReconnectAreNotifiedAfterFiveSecondsEach() {
        var notices = connectedAndNotified()
        _ = notices.linkChanged(up: false, now: at(20))
        #expect(notices.due(now: at(25)) == .disconnected)
        _ = notices.linkChanged(up: true, now: at(40))
        #expect(notices.due(now: at(44)) == nil)
        #expect(notices.due(now: at(45)) == .connected)
    }

    @Test func repeatedDisconnectsDoNotRestartTheFiveSeconds() {
        var notices = connectedAndNotified()
        #expect(notices.linkChanged(up: false, now: at(20)) == true)
        #expect(notices.linkChanged(up: false, now: at(22)) == false)
        #expect(notices.linkChanged(up: false, now: at(24)) == false)
        #expect(notices.due(now: at(25)) == .disconnected)
    }
}
