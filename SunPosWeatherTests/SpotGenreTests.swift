import Testing

@testable import SunPosWeather

struct SpotGenreTests {
  @Test func railwayHasSubjectAxisLabelAndArrow() {
    #expect(SpotGenre.railway.subjectAxisLabel == "列車進行方向")
    #expect(SpotGenre.railway.showsDirectionArrow == true)
  }

  @Test func landscapeHasNoSubjectAxis() {
    #expect(SpotGenre.landscape.subjectAxisLabel == nil)
  }

  @Test func aircraftHasSubjectAxisWithoutArrow() {
    #expect(SpotGenre.aircraft.subjectAxisLabel == "滑走路方位")
    #expect(SpotGenre.aircraft.showsDirectionArrow == false)
  }

  @Test func allCasesHaveUniqueRawValues() {
    let rawValues = SpotGenre.allCases.map(\.rawValue)
    #expect(Set(rawValues).count == rawValues.count)
  }

  @Test func rawValueRoundTrips() {
    for genre in SpotGenre.allCases {
      #expect(SpotGenre(rawValue: genre.rawValue) == genre)
    }
  }
}
