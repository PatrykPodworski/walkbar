import Testing
@testable import WalkbarCore

private func near(_ value: Double?, _ expected: Double) -> Bool {
    guard let value else { return false }
    return abs(value - expected) <= 1e-9
}

@Suite struct BodyInputTests {
    @Test func heightInCentimetresIsStoredInMetres() {
        #expect(near(BodyInput.heightCm.stored("175"), 1.75))
        #expect(near(BodyInput.heightCm.stored("175.5"), 1.755))
        #expect(near(BodyInput.heightCm.stored("175,5"), 1.755))
        #expect(near(BodyInput.heightCm.stored(" 175 "), 1.75))
    }

    @Test func heightOutOfTheRangeIsNotStored() {
        #expect(BodyInput.heightCm.stored("99") == nil)
        #expect(BodyInput.heightCm.stored("251") == nil)
        #expect(BodyInput.heightCm.stored("1.75") == nil)
        #expect(BodyInput.heightCm.stored("1,75") == nil)
        #expect(near(BodyInput.heightCm.stored("175"), 1.75))
    }

    @Test func heightThatIsNotANumberIsNotStored() {
        #expect(BodyInput.heightCm.stored("") == nil)
        #expect(BodyInput.heightCm.stored("abc") == nil)
        #expect(BodyInput.heightCm.stored("17a") == nil)
        #expect(near(BodyInput.heightCm.stored("175"), 1.75))
    }

    @Test func heightAtTheEndsOfTheRangeIsStored() {
        #expect(near(BodyInput.heightCm.stored("100"), 1.0))
        #expect(near(BodyInput.heightCm.stored("250"), 2.5))
    }

    @Test func storedHeightShowsInCentimetres() {
        #expect(BodyInput.heightCm.text(1.75) == "175")
        #expect(BodyInput.heightCm.text(1.755) == "175.5")
        #expect(BodyInput.heightCm.text(2.5) == "250")
    }

    @Test func storedHeightIsHeldInsideTheRange() {
        #expect(BodyInput.heightCm.holds(1.75))
        #expect(BodyInput.heightCm.holds(2.5))
        #expect(!BodyInput.heightCm.holds(0.99))
        #expect(!BodyInput.heightCm.holds(2.51))
    }

    @Test func weightIsStoredInKilograms() {
        #expect(BodyInput.weightKg.stored("70") == 70)
        #expect(BodyInput.weightKg.stored("70,5") == 70.5)
        #expect(BodyInput.weightKg.stored("29") == nil)
        #expect(BodyInput.weightKg.stored("301") == nil)
        #expect(BodyInput.weightKg.text(70) == "70")
    }
}
