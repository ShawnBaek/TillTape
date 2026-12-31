import Foundation
import Testing

@testable import TillTape

@Suite("Address correction")
struct ReceiptAddressCorrectorTests {
    private let corrector = ReceiptAddressCorrector.shared

    @Test(
        "A district that the city does not have becomes the one a letter away",
        arguments: [
            ("충청북도 청주시 시원구 청남로 1853", "충청북도 청주시 서원구 청남로 1853"),
            ("서울특별시 송피구 올림픽로 300", "서울특별시 송파구 올림픽로 300"),
            ("서울 강님구 테헤란로 1", "서울 강남구 테헤란로 1"),
        ]
    )
    func correctsDistrict(read: String, printed: String) {
        #expect(corrector.corrected([read]) == [printed])
    }

    @Test(
        "Everything else stays as it was read",
        arguments: [
            "충북 청주시 서원구 산남동 334-3", "서울 강서구 화곡로 302", "서울 강동구 성내로 25",
            "서울 중구 세종대로 110", "서울 우유 2,500", "대구 농구 교실", "청주시 시원한 맥주 3,000",
            "성수시 상당구사실대로 34", "성남시 시원구 1", "경기도 광주시 경안로 1", "청주시",
            "TOTAL 12.00", "",
        ]
    )
    func keepsOtherLines(line: String) {
        #expect(corrector.corrected([line]) == [line])
    }

    @Test("Every listed district is kept, and no two in a city can be mistaken for each other")
    func keepsListedDistricts() {
        for country in ReceiptRules.shared.countries {
            for (area, districts) in country.addressCorrections?.districts ?? [:] {
                #expect(Set(districts).count == districts.count, "\(area)")
                for district in districts {
                    #expect(district.count >= 3, "\(area) \(district)")
                    let line = "\(area) \(district) 1"
                    #expect(corrector.corrected([line]) == [line])
                }
            }
        }
    }

    @Test("Patterns for impossible text are valid")
    func patternsCompile() throws {
        for country in ReceiptRules.shared.countries {
            for pattern in country.addressCorrections?.impossibleTexts ?? [] {
                _ = try NSRegularExpression(pattern: pattern)
            }
        }
    }

    @Test("Another reading is used only where the text is impossible")
    func choosesAlternative() {
        let read = "9-13 상가동 B호~10호 (개신동"
        #expect(corrector.isImpossible(read))
        #expect(
            corrector.possibleReading(
                of: read,
                alternatives: [
                    read, "9~13 상가동 8호~10호 (개신동", "9-13 상가동 0호~10호 (개신동",
                    "9-13상가동 8호~10호(개신동",
                ]
            ) == "9-13 상가동 8호~10호 (개신동"
        )
        #expect(corrector.possibleReading(of: read, alternatives: [read]) == read)
    }

    @Test(
        "Unit names that can be printed are possible",
        arguments: ["8호~10호", "B호", "가동 B호 2층", "지하1층 B호~C호", "10호~12호", "B1호~3호"]
    )
    func allowsUnits(text: String) {
        #expect(!corrector.isImpossible(text))
    }

    @Test("A road name split over two lines is joined again")
    func joinsSplitRoad() {
        #expect(corrector.corrected(["수곡로99번", "김19"]) == ["수곡로99번", "길19"])
        #expect(corrector.corrected(["수곡로99번", "김정선"]) == ["수곡로99번", "김정선"])
        #expect(corrector.corrected(["주문번호 1번", "김밥 2"]) == ["주문번호 1번", "김밥 2"])
        #expect(corrector.corrected(["합계", "김19"]) == ["합계", "김19"])
    }
}
