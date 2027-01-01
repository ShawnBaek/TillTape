# Contributing to TillTape

TillTape reads receipts entirely on the device, so it gets better only when people add what their
country's receipts look like. Most contributions need no Swift: a few JSON files and some receipts.

> TillTape is private for now. Outside contributions open once it is public, under the
> [Apache License 2.0](LICENSE).

## Two folders

| Folder | Holds |
|---|---|
| `TillTape` | The library, its rules, made-up receipts, the evaluation tool and its baselines |
| `TillTapeSamples` | Photos of real receipts, their answers and their sources |

Swift Package Manager downloads a package's whole repository, so the photos are kept apart: apps
that use TillTape never download them. Put both folders side by side:

```text
your-folder/
  TillTape/
  TillTapeSamples/
```

`swift test` works without the samples and skips the one test that checks them. `tilltape-eval`
needs them. Run every command in this guide from `TillTape`; if the samples are somewhere else,
pass their path to `tilltape-eval` first.

## What to contribute

| You want to | Change | Swift? |
|---|---|---|
| Teach it a label it misses, such as a word for "total" | `Rules/Languages/<code>.json` | No |
| Add a country | A country rule, a made-up receipt, and samples if you have them | No |
| Show a receipt it reads wrong | A sample or a made-up receipt that fails | No |
| Improve reading itself | `Sources/TillTape` with a test that failed before | Yes |

**Every change to recognition needs a test case.** A pull request that adds a country or a label
without one is not merged, because nothing would notice when a later change breaks it.

## How changes are decided: measure first

Recognition has no single right answer in code. A new label can fix one shop and break another, and
an image filter that looks helpful can make other photos unreadable. So TillTape uses
**evaluation-driven development**: receipts with known answers decide, not opinions about the code.

It works like test-driven development, except that a test is right or wrong, while recognition is
right on a share of receipts:

1. **Measure** the samples before you change anything. This is the baseline.
2. **Look at one receipt that fails**, and find out why. `--verbose` prints what was read.
3. **Change one thing**: a rule, a prompt or code.
4. **Measure again**, every country, not only yours.
5. **Keep it only if the numbers say so.** If a country gets worse, change it or drop it.

Unit tests still cover logic that has one right answer, such as reading `1.234,56`.

### An example

Photos taken at an angle were read poorly, and four corrections looked reasonable. Each was run on
the same 60 receipts, all there were then. The numbers are the share of receipts whose total was on the same row as its
label:

| Correction | Indonesia | South Korea | Malaysia | Decision |
|---|---|---|---|---|
| None | 76.7% | 86.7% | 86.7% | Baseline |
| More contrast, no color | 63.3% | 93.3% | 80.0% | Dropped: two countries got worse |
| Document enhancer | 76.7% | 100% | 86.7% | Dropped: Malaysia lost a total elsewhere |
| Enlarge every photo | 80.0% | 100% | 86.7% | Only used when no total is found |
| Flatten the paper | 86.7% | 86.7% | 86.7% | Used on every photo |
| Flatten, then enlarge if no total | 86.7% | 93.3% | 86.7% | **Merged**, 0.02 s slower per photo |

More contrast looked right on Korean receipts alone. Only the other countries showed the damage.

### Tuning and holdout samples

If you adjust rules until every sample passes, you may only have learned those samples. So some are
marked `holdout`: they are measured, but nobody uses them to decide what to change. When tuning
samples improve and holdout samples do not, the change does not help new receipts.

- Look into failures with `--split tuning --verbose`.
- Do not read holdout failures while you work on a change.
- About one in three new samples should be `holdout`.

The idea comes from Apple's
[Meet the Evaluations framework](https://developer.apple.com/videos/play/wwdc2026/298/) (WWDC26).
TillTape has its own small tool, `tilltape-eval`, and does not use that framework.

## Add a country

1. **Language**, if it is new: `Sources/TillTape/Resources/Rules/Languages/<code>.json`

   ```json
   {
     "language": "ko",
     "name": "Korean",
     "totalLabels": ["합계", "총액", "결제금액"],
     "subtotalLabels": ["소계"],
     "orientationHints": ["영수증"],
     "columnHeadings": ["상품명", "단가", "수량", "금액"]
   }
   ```

   - `totalLabels`: the final amount paid. Never put a subtotal, tax or change label here.
   - `subtotalLabels`: amounts that are not the final one.
   - `orientationHints` (optional): other common words, used only to judge whether a photo was read
     the right way up.
   - `columnHeadings` (optional): single words that head the columns of an item table, used to keep
     the heading row out of the items.
   - `currency` (optional): the ISO 4217 code, only when receipts in this language are practically
     always in one currency. Leave it out for a language that countries with different currencies
     share, such as English or Spanish.
   - Upper and lower case, Latin accents and spaces inside Chinese, Japanese, Korean and Thai
     labels do not matter, so one spelling is enough.

2. **Country**: `Sources/TillTape/Resources/Rules/Countries/<CC>.json`, named with its ISO 3166-1
   two-letter code.

   ```json
   {
     "country": "KR",
     "alpha3": "KOR",
     "name": "South Korea",
     "currency": "KRW",
     "languages": ["ko"],
     "taxLabels": ["부가세"],
     "addressPatterns": {
       "postcode": "(?:^|\\()\\s*(\\d{5})(?![\\d-])"
     }
   }
   ```

   - `alpha3`: the ISO 3166-1 three-letter code.
   - `languages`: the first one, with the country, also decides in which order a date such as
     04/05/2026 is read.
   - `addressClues` (optional): regular expressions for text that only an address in this country
     has, such as a province before a city, or only its tax numbers, such as a Spanish CIF. They
     set the receipt's country, and its currency when that is not clearly printed, so a miss is
     better than a wrong match: a city name alone is also a dish or a shop. Upper and lower case
     matter, and the lines are searched as one text with line breaks. Add an address and a few
     similar texts that are not addresses to `ReceiptCurrencyResolverTests.swift`.
   - `addressPatterns` (optional): regular expressions that split an address into the parts of
     [RFC 9553](https://www.rfc-editor.org/rfc/rfc9553.html#section-2.5.1): `postcode`, `region`,
     `locality` (city or town) and `district`. Each has exactly one group, which is the value. Leave
     out a part you cannot find reliably. Add an example to `ReceiptAddressTests.swift`: a test
     fails while a country has none.
   - `addressCorrections` (optional): facts that show when a character of an address was misread.
     `KR.json` has all three kinds:
     - `impossibleTexts`: regular expressions for text that no address has, such as `B호~10호`. Another
       reading that Vision offers is used instead, if one fits.
     - `districts`: every district name of three or more letters in a city. A name that the city does
       not have is replaced only when exactly one of its names is a single letter away.
     - `breakableWords`: words after a number that may be split over two lines.

     List facts that hold for the whole country, not fixes for one receipt. Add a misread line, and
     similar lines that must stay as they are, to `ReceiptAddressCorrectorTests.swift`.

3. **A made-up receipt**, described next. It is required: a test fails while a country has none.
4. **Real samples**, if you have receipts you may share.

## Add a test case

### A made-up receipt

This is the easiest kind, and has no privacy or copyright concerns. Add an entry to
`Tests/TillTapeTests/Resources/DrawnReceipts.json`. Each row is one printed line: the left text,
then the right one.

```json
{
  "country": "KR",
  "rows": [
    ["여행 카페"],
    ["2026-10-26 12:41"],
    ["아메리카노 2", "9,000"],
    ["소 계", "9,000"],
    ["합 계", "9,000"],
    ["받은금액", "10,000"],
    ["거스름돈", "1,000"]
  ],
  "expected": {
    "total": 9000,
    "currency": "KRW",
    "date": "2026-10-26",
    "merchant": "여행 카페",
    "items": [{ "name": "아메리카노", "price": 9000, "quantity": 2 }]
  }
}
```

Copy the layout of a real receipt but invent the shop, names and numbers. Include what makes your
country's receipts hard: tax lines, rounding, cash and change, or an amount without decimals. The
tests draw it level and tilted, and read it with Vision.

### A real receipt

Put one photo and its answers in a folder of their own, in `TillTapeSamples`:

```text
TillTapeSamples/KR/cafe-receipt-01/
  receipt.jpg
  expected.json
```

```json
{
  "split": "tuning",
  "total": 12000,
  "currency": "KRW",
  "date": "2026-10-26",
  "merchant": "여행 카페",
  "address": "서울특별시 중구 세종대로 110",
  "items": [{ "name": "아메리카노", "price": 9000, "quantity": 2 }]
}
```

| Field | Meaning |
|---|---|
| `total`, `currency` | Required. The final amount paid, and its ISO 4217 code even when it is not printed. |
| `date` | `yyyy-MM-dd`. |
| `merchant` | As printed. |
| `address` | The merchant's address as printed, lines joined by a space. No phone or tax number. |
| `items` | Lines that must be found. `price` is the line price; the list may be partial. |
| `split` | `tuning` (the default) or `holdout`. See below. |
| `source` | Only for a public dataset: its heading in `TillTapeSamples/ATTRIBUTION.md`. |

Type the answers from the paper, not from what TillTape read. Leave out a field you are unsure of:
it is then not graded. An empty string means the receipt does not print it.

Photos of all kinds help: creased, faint, tilted, sideways or in poor light.

### Before you add a photo

- [ ] It is your own receipt, or its license allows sharing. For a dataset, add its source, license
      and your changes to `TillTapeSamples/ATTRIBUTION.md`.
      A non-commercial or no-derivatives license does not fit. ShareAlike does, but the changed photo
      keeps that license.
- [ ] Names, phone numbers, addresses of people, signatures, and card, account, membership and
      approval numbers are covered with solid boxes. Blur can be undone.
- [ ] Barcodes and QR codes are covered, because they can hold the same numbers.
- [ ] Location and camera data are removed from the file.
- [ ] The longest side is at most 1600 pixels, and the file at most 300 KB, because
      every contributor downloads all samples.

A photo stays in the Git history after it is deleted, so check before you commit.

## Check your change

```bash
swift test
```

```bash
swift run -c release tilltape-eval --ocr --country KR --split tuning --verbose
```

`--ocr` checks reading alone. It works on any Mac with macOS 27 and shows what was read on each
receipt that failed. The full check also runs the on-device model, so it needs a Mac with Apple
Intelligence:

```bash
swift run -c release tilltape-eval --country KR --split tuning --verbose
```

Before you open a pull request, run it on every sample, without `--country` and `--split`.

### Speed

Every run prints how long one receipt took: the median, and the time nine out of ten stayed within.
Speed depends on the Mac, so it is only compared with a run on the same model and macOS version.
Measure both sides on your own Mac, with nothing else busy. On `main`:

```bash
swift run -c release tilltape-eval --ocr --write-baseline --baseline /tmp/before.json
```

Then on your branch, which fails if it is more than 25% slower:

```bash
swift run -c release tilltape-eval --ocr --baseline /tmp/before.json
```

### Size

```bash
Scripts/measure-size.sh
```

It links a small program with and without TillTape, and prints what the library adds to an app.

## What must pass before a merge

1. `swift test` passes.
2. No country gets worse than `Baselines/ocr.json` and `Baselines/recognition.json`, yours or any
   other.
3. A field with 20 or more labelled samples in a country reaches its minimum:

   | Field | Minimum |
   |---|---|
   | Total, currency, date | 95% |
   | Merchant | 90% |
   | Address, items, OCR | Measured only; must not get worse |

   With fewer than 20 the field is experimental: it is measured, and only rule 2 applies.
4. Reading is at most 25% slower than `main` on the same Mac.
5. The library adds at most 500 KB to an app.
6. The pull request shows the results of these checks, with the Mac model and macOS version. Vision
   and the model change with the system, so compare runs from the same version.

An accuracy gain can be worth more time or size. Then show both numbers, and the maintainer decides.

The baselines belong to the code, so they are in `TillTape`. When results improve, update them in
the same pull request. When you add samples, the samples are merged first, and a pull request to
`TillTape` then updates the baselines:

```bash
swift run -c release tilltape-eval --ocr --write-baseline
```

```bash
swift run -c release tilltape-eval --write-baseline
```

A new hard sample can lower a country's percentage without anything getting worse. Say so in the
pull request, and show that the older samples still give the same result.

## Changing Swift code

- Start with a test that fails, then make it pass.
- `TillTape` stays offline: no network calls, no logging of receipt contents, no user-facing text
  and no third-party dependencies. Screens belong in `TillTapeUI`.
- Country and language facts belong in the JSON rules, not in Swift.
- Format with `swift format --in-place --recursive Sources Tests Examples Scripts`.
