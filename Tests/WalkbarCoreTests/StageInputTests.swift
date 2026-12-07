import Testing
@testable import WalkbarCore

@Suite struct StageInputTests {
    @Test func aDurationIsTypedAsMinutesAndSeconds() {
        #expect(StageInput.seconds("10:00") == 600)
        #expect(StageInput.seconds("1:30") == 90)
        #expect(StageInput.seconds("1:05:00") == 3900)
        #expect(StageInput.seconds(" 0:45 ") == 45)
    }

    @Test func aBareNumberCountsAsMinutes() {
        #expect(StageInput.seconds("10") == 600)
        #expect(StageInput.seconds("90") == 5400)
    }

    @Test func aDurationThatIsZeroOrMalformedHasNoValue() {
        #expect(StageInput.seconds("0:00") == nil)
        #expect(StageInput.seconds("0") == nil)
        #expect(StageInput.seconds("abc") == nil)
        #expect(StageInput.seconds("1:75") == nil)
        #expect(StageInput.seconds("1:5") == nil)
        #expect(StageInput.seconds("1:60:00") == nil)
        #expect(StageInput.seconds("") == nil)
        #expect(StageInput.seconds("-1") == nil)
        #expect(StageInput.seconds("1.5") == nil)
        #expect(StageInput.seconds("1:30") == 90)
    }

    @Test func aDurationIsShownAsMinutesAndSeconds() {
        #expect(StageInput.text(seconds: 600) == "10:00")
        #expect(StageInput.text(seconds: 90) == "1:30")
        #expect(StageInput.text(seconds: 3900) == "1:05:00")
        #expect(StageInput.text(seconds: 0) == "0:00")
    }

    @Test func aNumberTakesAPointOrAComma() {
        #expect(StageInput.number("1.25") == 1.25)
        #expect(StageInput.number("1,25") == 1.25)
        #expect(StageInput.number(" 5 ") == 5)
        #expect(StageInput.number("abc") == nil)
        #expect(StageInput.number("") == nil)
    }

    @Test func aDistanceShowsOneDecimalAtLeastAndTwoAtMost() {
        #expect(StageInput.text(km: 1.0) == "1.0")
        #expect(StageInput.text(km: 0.25) == "0.25")
        #expect(StageInput.text(km: 0.5) == "0.5")
        #expect(StageInput.text(km: 12) == "12.0")
    }

    @Test func aSpeedShowsOneDecimal() {
        #expect(StageInput.text(kmh: 3) == "3.0")
        #expect(StageInput.text(kmh: 5.5) == "5.5")
    }
}
