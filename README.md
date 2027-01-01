<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/readme-design/cover-dark.png">
  <img src="docs/readme-design/cover.png" width="936" alt="TillTape. A roll of receipt paper unrolls, with the total highlighted.">
</picture>

Offline receipt recognition for iOS and macOS. Photos and text never leave the device.

> Private. Version 0.0.1.

Text is read with Vision and structured with Apple's on-device model, so it needs iOS 27 or
macOS 27 on a device with Apple Intelligence turned on. The system downloads that model once;
recognition itself uses no network.

## Modules

| Module | Purpose |
|---|---|
| `TillTape` | Recognition. No UI, no user-facing text. |
| `TillTapeUI` | Optional SwiftUI views: choosing receipt lines, with replaceable highlights, and brackets on the paper in the camera. |
| `tilltape-eval` | Measures accuracy per country. |

```swift
for try await update in ReceiptAnalyzer().streamReceipt(from: cgImage) {
    // update.ocr: line positions, update.event: the field just found, update.receiptModel: so far
}
```

`streamReceipt` also takes the photo's orientation, lines the user highlighted, the currency
you expect, and whether the model reads text, the photo or both.

## Currency

Many receipts print no currency, or only a `$` that several share. The strongest hint then decides:

1. the currency the receipt clearly prints, such as `₩`, `KRW` or `US$`
2. the country of the printed address or tax number
3. the country the model read from the rest of the text
4. the language, when its receipts are practically always in one currency, such as Korean
5. `expectedCurrencyCode`, such as the currency of where the photo was taken, when a shared symbol
   fits it

The expected currency comes last because receipts are often scanned after the trip. When a receipt
says nothing about its currency, the result has none, and your app decides.

## Live camera

Each type does one job, so the app decides how a scan looks and when it ends:

| Type | Job |
|---|---|
| `ReceiptPreviewReader` | Reads the text in a camera frame |
| `ReceiptPaperDetector` | Finds the four corners of the paper in a camera frame |
| `ReceiptFrameStability` | Decides from the text when the receipt is complete |
| `ReceiptAnalyzer` | Turns the finished photo into a `ReceiptModel` |
| `ReceiptVideoFrames` | Delivers the frames of a video file as a camera would |

The detector runs on a queue of its own. Reading never waits for it, and a receipt whose corners are
not found is still read.

```swift
if let paper = try await detector.paper(in: frame) {
    let corners = paper.corners.points(in: imageFrame)  // clockwise from the top left
}
```

`ReceiptPaperBrackets` in `TillTapeUI` draws brackets on those corners. They snap onto the paper,
follow it and fade when it is lost, and the app sets their colors. With Reduce Motion on only the
fades are animated.

### In the Simulator

The Simulator has no camera, so a video takes its place. Its frames go through the same types as
camera frames:

```swift
for try await frame in ReceiptVideoFrames(url: video) {
    let lines = try await reader.lines(in: frame.image)
    if stability.observe(lines, at: frame.time) { break }
}
```

`Examples/TillTapeExample` is a small app with a live scan from a video or the camera, and a scan of
a photo. It comes with a made-up receipt as a video and as a photo. Open
`TillTapeExample.xcodeproj`, pick a Simulator and run. To try your own files, drag them onto the
Simulator and choose them in the app. To start a scan at launch, pass `-scan video`, `-scan photo`
or `-scan <path of a file>`.

The fields appear once the on-device model has read the receipt, so the Mac needs Apple Intelligence.
The first scan after an installation can fail in the Simulator with a `SensitiveContentAnalysisML`
error; Scan Again reads the receipt.
To use the camera, choose your team and a bundle identifier of your own, then run on a device.

## How a photo is read

1. The outline of the paper is found and flattened, which undoes the angle of the photo.
2. Vision reads the text. A sideways photo is turned, and one without a readable total is read again
   enlarged and then unflattened.
3. Pieces on one printed row are joined along the slope of the text, so a label keeps its amount.
4. The on-device model fills in the receipt.
5. Totals, dates, currencies and quantities are checked against the text, and corrected when it
   proves them wrong.

`ReceiptOCRResult.selectableLines` and `photoLines` are placed on the photo as it was taken, not on
the flattened copy.

## Formats

| Field | Standard |
|---|---|
| Date | ISO 8601, or as printed when day and month are not clear |
| Currency | ISO 4217 |
| Country | ISO 3166-1 |
| Address | The `Address` object of [RFC 9553](https://www.rfc-editor.org/rfc/rfc9553.html#section-2.5.1) |

`ReceiptModel.address` keeps the address as printed in `full`, and splits off the parts it can find:

```json
{
  "full": "NO 2 & 4, JALAN BAYU 4, BANDAR SERI ALAM, 81750 MASAI, JOHOR",
  "components": [
    { "kind": "postcode", "value": "81750" },
    { "kind": "region", "value": "JOHOR" },
    { "kind": "locality", "value": "MASAI" }
  ],
  "countryCode": "MY"
}
```

Parts that are not printed are left out, never guessed. Vietnam has no address patterns yet, so only
`full` and `countryCode` are given. ISO 19160-4 also standardizes postal address components, but RFC
9553 is free to read, already has a JSON form, and allows an address whose parts are unknown.

## Your own UI

- Change the color: `ReceiptLineSelector(...).tint(.yellow)`
- Draw lines yourself: `ReceiptLineSelector(...) { line in line.path.stroke(.red) }`
- Replace the screen: use `ReceiptOCRResult.selectableLines` and `ReceiptLineSelection` directly.

## Accuracy, speed and size

Every change is measured on receipts with known answers, country by country.
`tilltape-eval` runs that check, and [CONTRIBUTING.md](CONTRIBUTING.md) explains the method and the
limits.

The finished receipt from the on-device model, on 155 public receipts with the version that became
0.0.2:

| Country | Total | Currency | Date | Merchant | Address | Items |
|---|---|---|---|---|---|---|
| Indonesia | 28 / 30 | 7 / 30 | – | – | – | 17 / 30 |
| South Korea | 15 / 15 | 15 / 15 | 15 / 15 | 0 / 2 | 14 / 15 | 3 / 4 |
| Malaysia | 13 / 15 | 14 / 15 | 15 / 15 | 11 / 15 | 11 / 14 | – |
| United States | 9 / 10 | 7 / 10 | 5 / 5 | 6 / 9 | 9 / 9 | 6 / 10 |
| United Kingdom | 10 / 10 | 9 / 10 | 3 / 3 | 6 / 9 | 4 / 8 | 5 / 10 |
| Singapore | 10 / 10 | 10 / 10 | 9 / 10 | 5 / 9 | 5 / 9 | 7 / 9 |
| Germany | 7 / 10 | 9 / 10 | 8 / 10 | 6 / 10 | 7 / 10 | 5 / 10 |
| France | 10 / 10 | 10 / 10 | 10 / 10 | 6 / 9 | 8 / 10 | 7 / 10 |
| Italy | 10 / 10 | 10 / 10 | 8 / 9 | 4 / 10 | 7 / 9 | 8 / 10 |
| Spain | 10 / 10 | 9 / 10 | 7 / 8 | 3 / 10 | 6 / 9 | 6 / 10 |
| Japan | 10 / 11 | 11 / 11 | 10 / 11 | 3 / 10 | 8 / 9 | 5 / 10 |
| China | 10 / 10 | 4 / 10 | 9 / 9 | 6 / 8 | 4 / 7 | 5 / 9 |
| Thailand | 2 / 3 | 2 / 3 | 1 / 3 | 1 / 3 | 1 / 1 | 1 / 1 |
| Vietnam | 1 / 1 | 0 / 1 | – | – | – | 1 / 1 |
| **All** | 145 / 155 (94%) | 117 / 155 (75%) | 100 / 108 (93%) | 57 / 104 (55%) | 84 / 110 (76%) | 76 / 124 (61%) |

How this is counted:

- The currency is read without a location. A dash means no receipt of the country has that label.
- A merchant or address must match in every letter and digit; case, spaces and punctuation do not
  count. Of a date, only the day is compared.
- Items count only when every labelled item has the right price, line or unit, and the right
  quantity. Its name may be longer or shorter than the label, a missing quantity is one, and extra
  items are not counted. Three labelled items have no price to compare.
- The rules for Korean tax, rounded totals and two kinds of address text were applied to saved
  model answers. The model was not run again after they were added.
- Some known wrong receipts and their causes are in
  [issue 20](https://github.com/ShawnBaek/TillTape/issues/20).

Reading alone (`--ocr`), on 155 public receipts with a Mac16,8 and macOS 27.2.1:

| Country | Samples | Total was read | Total was on its label's row | Whole address was read exactly |
|---|---|---|---|---|
| Indonesia | 30 | 96.7% | 86.7% | No labels: blurred in the photos |
| South Korea | 15 | 100% | 93.3% | 92.9% of 14 |
| Malaysia | 15 | 100% | 86.7% | 85.7% of 14 |
| United States | 10 | 90% | 90% | 100% of 8 |
| United Kingdom | 10 | 100% | 90% | 75% of 4 |
| Singapore | 10 | 100% | 90% | 75% of 8 |
| Germany | 10 | 90% | 70% | 80% of 10 |
| France | 10 | 100% | 100% | 88.9% of 9 |
| Italy | 10 | 100% | 100% | 77.8% of 9 |
| Spain | 10 | 90% | 90% | 88.9% of 9 |
| Japan | 11 | 100% | 90.9% | 83.3% of 6 |
| China | 10 | 100% | 90% | 100% of 2 |
| Thailand | 3 | 100% | 66.7% | 100% of 1 |
| Vietnam | 1 | 100% | 100% | No labels |

One wrong character anywhere in an address counts as wrong. How far to trust these numbers:

- Most countries have about ten receipts, so one receipt moves a number by ten points. Thailand and
  Vietnam have too few to say anything.
- Labels were added after looking at these same photos. Only 20 of them, all from Indonesia, are
  holdout samples. Expect less from new receipts.
- The Korean addresses come from only a few shops.

Speed and size:

- Speed of reading alone: 0.15 s per photo at the median, and 0.28 s or less for nine out of ten.
- Speed of a finished receipt: 9.7 s at the median, and 17 s or less for nine out of ten. Its total
  is there after 5.1 s at the median.
- Size: about 410 KB added to an app, measured with `Scripts/measure-size.sh`.

## Contributing

A country needs no Swift: a few JSON files and a test receipt. See
[CONTRIBUTING.md](CONTRIBUTING.md). Sample photos are kept apart in `TillTapeSamples`, so apps that
use TillTape do not download them. They come from public datasets credited in
`TillTapeSamples/ATTRIBUTION.md`.

## License

TillTape is available under the [Apache License 2.0](LICENSE). When you distribute an app that uses
it, include the license and the text of [NOTICE](NOTICE), for example on the app's list of open
source licenses. The sample photos in `TillTapeSamples` keep their own licenses.

## References

- [Meet the Evaluations framework](https://developer.apple.com/videos/play/wwdc2026/298/), WWDC26:
  evaluation-driven development, which checks every change against measured results. TillTape
  follows the same idea, but does not use the framework itself.
