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

  /// 風景の被写体は山にも建物にもなり、高さは地点ごとに違う。代表値を決めると必ず外れるので
  /// nil ＝「実寸の表示自体を出さない」契約にしてある（`subjectAxisLabel` の nil と同じ考え方）
  @Test func landscapeHasNoSubjectHeight() {
    #expect(SpotGenre.landscape.subjectHeightMeters == nil)
  }

  @Test func otherGenresHaveAPlausibleSubjectHeight() throws {
    for genre in SpotGenre.allCases where genre != .landscape {
      let height = try #require(genre.subjectHeightMeters, "\(genre) に被写体高さが無い")
      #expect(height > 0)
      #expect(height < 100)
    }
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
