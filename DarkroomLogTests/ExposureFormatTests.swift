import Testing
@testable import DarkroomLog

@MainActor
struct ExposureFormatTests {
    @Test func formatsSingleValues() {
        #expect(formatExposure(0) == "0s")
        #expect(formatExposure(45) == "45s")
        #expect(formatExposure(59) == "59s")
        #expect(formatExposure(60) == "1:00")
        #expect(formatExposure(270) == "4:30")
        #expect(formatExposure(3600) == "60:00")
    }

    @Test func joinsMultipleValues() {
        #expect(formatExposures([10, 150]) == "10s · 2:30")
    }
}
