import XCTest
@testable import CostEstimatorKit

final class PriceTests: XCTestCase {
    func testCachedRateDefaultsToTheFreshInputRate() throws {
        let price = try ModelPrice(model: "m", inputPerMillion: 300, outputPerMillion: 900)
        XCTAssertEqual(price.cachedInputPerMillion, 300)

        let discounted = try ModelPrice(
            model: "m",
            inputPerMillion: 300,
            outputPerMillion: 900,
            cachedInputPerMillion: 30
        )
        XCTAssertEqual(discounted.cachedInputPerMillion, 30)
    }

    func testNegativeRatesAreRefusedOnEveryAxis() {
        for (input, output, cached) in [(-1, 1, nil), (1, -1, nil), (1, 1, Optional(-1))] {
            XCTAssertThrowsError(
                try ModelPrice(
                    model: "m",
                    inputPerMillion: input,
                    outputPerMillion: output,
                    cachedInputPerMillion: cached
                )
            ) { error in
                XCTAssertEqual(error as? EstimatorError, .negativeRate(ModelID("m")))
            }
        }
    }

    func testChargeTruncatesTowardZero() {
        XCTAssertEqual(ModelPrice.charge(tokens: 1_000, perMillion: 300_000_000), 300_000)
        XCTAssertEqual(ModelPrice.charge(tokens: 1, perMillion: 999_999), 0)
        XCTAssertEqual(ModelPrice.charge(tokens: 0, perMillion: 300_000_000), 0)
    }

    func testPriceBookRefusesDuplicatesAndUnknownModels() throws {
        let book = try Fixtures.priceBook()
        XCTAssertEqual(book.models, [ModelID("economy"), ModelID("flagship")])
        XCTAssertEqual(try book.price(for: Fixtures.economy).inputPerMillion, 25_000_000)

        XCTAssertThrowsError(try book.price(for: ModelID("absent"))) { error in
            XCTAssertEqual(error as? EstimatorError, .unknownModel(ModelID("absent")))
        }
        let price = try ModelPrice(model: "dup", inputPerMillion: 1, outputPerMillion: 1)
        XCTAssertThrowsError(try PriceBook([("dup", price), ("dup", price)])) { error in
            XCTAssertEqual(error as? EstimatorError, .duplicateModel(ModelID("dup")))
        }
        XCTAssertEqual(try PriceBook([]).models, [])
    }
}
