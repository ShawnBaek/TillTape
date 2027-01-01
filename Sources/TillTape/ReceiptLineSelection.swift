import CoreGraphics

/// One recognized line and where it is on the photo.
///
/// Corners are normalized to the image with the origin at the top-left, ready for drawing, unlike
/// those of ``ReceiptQuadrilateral``. In ``ReceiptOCRResult/selectableLines`` and
/// ``ReceiptOCRResult/photoLines`` that image is the photo as taken.
public struct ReceiptSelectableLine: Identifiable, Equatable, Sendable {
    /// The position in the list the line came from.
    public let id: Int
    public let text: String
    public let topLeft: CGPoint
    public let topRight: CGPoint
    public let bottomRight: CGPoint
    public let bottomLeft: CGPoint
    /// Indexes into `ReceiptOCRResult.textLines`. Vision often reads an
    /// item name and its price as two lines; a row holds both.
    public let textLineIDs: [Int]

    public init(
        id: Int,
        text: String,
        topLeft: CGPoint,
        topRight: CGPoint,
        bottomRight: CGPoint,
        bottomLeft: CGPoint,
        textLineIDs: [Int]? = nil
    ) {
        self.id = id
        self.text = text
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomRight = bottomRight
        self.bottomLeft = bottomLeft
        self.textLineIDs = textLineIDs ?? [id]
    }

    /// Normalized center, used to decide whether a drawn box covers the line.
    public var center: CGPoint {
        CGPoint(
            x: (topLeft.x + topRight.x + bottomRight.x + bottomLeft.x) / 4,
            y: (topLeft.y + topRight.y + bottomRight.y + bottomLeft.y) / 4
        )
    }

    /// The highlight shape in `rect`, the on-screen frame of the image.
    /// `progress` keeps the leading part while a finger is still moving.
    public func path(in rect: CGRect, progress: CGFloat = 1) -> CGPath {
        let fraction = min(max(progress, 0), 1)
        let corners = mappedCorners(in: rect, verticalPadding: 0.15)
        let path = CGMutablePath()
        path.addLines(between: [
            corners.topLeft,
            corners.topLeft.interpolated(to: corners.topRight, by: fraction),
            corners.bottomLeft.interpolated(to: corners.bottomRight, by: fraction),
            corners.bottomLeft,
        ])
        path.closeSubpath()
        return path
    }

    /// Hit test with extra room above and below so a finger can follow the line.
    public func contains(_ point: CGPoint, in rect: CGRect) -> Bool {
        let corners = mappedCorners(in: rect, verticalPadding: 0.4)
        let path = CGMutablePath()
        path.addLines(between: [
            corners.topLeft, corners.topRight,
            corners.bottomRight, corners.bottomLeft,
        ])
        path.closeSubpath()
        return path.contains(point)
    }

    /// Position along the line, 0 at the leading edge and 1 at the trailing edge.
    public func progress(of point: CGPoint, in rect: CGRect) -> CGFloat {
        let corners = mappedCorners(in: rect, verticalPadding: 0)
        let start = corners.topLeft.interpolated(to: corners.bottomLeft, by: 0.5)
        let end = corners.topRight.interpolated(to: corners.bottomRight, by: 0.5)
        let axis = CGPoint(x: end.x - start.x, y: end.y - start.y)
        let lengthSquared = axis.x * axis.x + axis.y * axis.y
        guard lengthSquared > 0 else { return 0 }
        let offset = CGPoint(x: point.x - start.x, y: point.y - start.y)
        let projection = (offset.x * axis.x + offset.y * axis.y) / lengthSquared
        return min(max(projection, 0), 1)
    }

    private func mappedCorners(
        in rect: CGRect,
        verticalPadding: CGFloat
    ) -> (topLeft: CGPoint, topRight: CGPoint, bottomRight: CGPoint, bottomLeft: CGPoint) {
        func map(_ point: CGPoint) -> CGPoint {
            CGPoint(
                x: rect.minX + point.x * rect.width,
                y: rect.minY + point.y * rect.height
            )
        }
        let topLeft = map(self.topLeft)
        let topRight = map(self.topRight)
        let bottomRight = map(self.bottomRight)
        let bottomLeft = map(self.bottomLeft)
        return (
            topLeft.interpolated(to: bottomLeft, by: -verticalPadding),
            topRight.interpolated(to: bottomRight, by: -verticalPadding),
            bottomRight.interpolated(to: topRight, by: -verticalPadding),
            bottomLeft.interpolated(to: topLeft, by: -verticalPadding)
        )
    }
}

extension ReceiptSelectableLine {
    /// Joins pieces that sit on the same printed row, left to right, so a
    /// swipe across "Flat White x2 ... $11.00" takes the price too. Rows run
    /// top to bottom and are numbered from 0.
    ///
    /// A receipt is rarely photographed level, so a label and its amount can sit a whole row
    /// apart vertically. Pieces are compared along the slope of the text instead: the closest
    /// pairs join first, and two pieces that overlap horizontally never share a row. The slope
    /// comes from the corners of the pieces. When the corners are level, it also comes from
    /// ``layoutSlope(of:)``, whichever brings a pair closer.
    ///
    /// Time is O(n² log n) and space is O(n²) for n pieces, with a few pieces per row.
    ///
    /// - Parameter pieces: Recognized pieces, with the text roughly upright.
    /// - Returns: One line per printed row.
    public static func rows(from pieces: [ReceiptSelectableLine]) -> [ReceiptSelectableLine] {
        let slope = typicalSlope(of: pieces)
        let layoutSlope = abs(slope) < levelSlope ? layoutSlope(of: pieces) : nil
        var links: [(cost: CGFloat, first: Int, second: Int)] = []
        for first in pieces.indices {
            for second in pieces.indices.dropFirst(first + 1) {
                let cost = pieces[first]
                    .rowDistance(to: pieces[second], slope: slope, layoutSlope: layoutSlope)
                if cost <= maximumRowDistance {
                    links.append((cost, first, second))
                }
            }
        }
        links.sort { ($0.cost, $0.first, $0.second) < ($1.cost, $1.first, $1.second) }

        var rowIndexes = Array(pieces.indices)
        var rows = pieces.map { [$0] }
        for link in links {
            let target = rowIndexes[link.first]
            let source = rowIndexes[link.second]
            guard target != source,
                !rows[target]
                    .contains(where: { piece in
                        rows[source].contains { piece.overlapsHorizontally($0) }
                    })
            else { continue }
            rows[target] += rows[source]
            rows[source] = []
            for index in rowIndexes.indices where rowIndexes[index] == source {
                rowIndexes[index] = target
            }
        }
        return
            rows
            .filter { !$0.isEmpty }
            .map { row in row.sorted { $0.center.x < $1.center.x } }
            .sorted { levelCenter(of: $0, slope: slope) < levelCenter(of: $1, slope: slope) }
            .enumerated()
            .map { index, row in
                let first = row[0]
                let last = row[row.count - 1]
                return ReceiptSelectableLine(
                    id: index,
                    text: row.map(\.text).joined(separator: " "),
                    topLeft: first.topLeft,
                    topRight: last.topRight,
                    bottomRight: last.bottomRight,
                    bottomLeft: first.bottomLeft,
                    textLineIDs: row.flatMap(\.textLineIDs)
                )
            }
    }

    /// The largest distance between two pieces of one row, in heights of the shorter piece.
    ///
    /// Printed rows usually sit about one height apart, so this leaves room for bent paper.
    private static let maximumRowDistance: CGFloat = 0.7

    /// The median slope of the pieces, weighted by width because short pieces are noisy.
    private static func typicalSlope(of pieces: [ReceiptSelectableLine]) -> CGFloat {
        let ordered = pieces.filter { $0.width > 0 }.sorted { $0.slope < $1.slope }
        let middle = ordered.reduce(0) { $0 + $1.width } / 2
        var covered: CGFloat = 0
        for piece in ordered {
            covered += piece.width
            if covered >= middle { return piece.slope }
        }
        return 0
    }

    /// The typical slope below which the corners are taken to say that the text is level.
    private static let levelSlope: CGFloat = 0.01

    /// The flattest and the steepest slope ``layoutSlope(of:)`` reports, about 1 and 11
    /// degrees. A flatter one is within what the corners already allow for.
    private static let layoutSlopes: ClosedRange<CGFloat> = 0.015...0.2

    /// How far apart slopes can be and still count as agreeing in ``layoutSlope(of:)``.
    private static let layoutSlopeWindow: CGFloat = 0.02

    /// The slope that most pairs of side-by-side pieces agree on, or `nil` when fewer than
    /// three pairs agree or the slope is flatter than ``layoutSlopes``.
    ///
    /// Vision often reports level corners for text in a photo taken at an angle. The slope
    /// then shows only in how far each amount sits above or below its label. Every pair of
    /// pieces that are side by side and less than one height apart votes for the slope
    /// between their centers, and the densest group of votes wins. Among equal groups the
    /// flattest wins.
    ///
    /// Time is O(n² log n) and space is O(n²) for n pieces.
    private static func layoutSlope(of pieces: [ReceiptSelectableLine]) -> CGFloat? {
        var slopes: [CGFloat] = []
        for first in pieces.indices {
            for second in pieces.indices.dropFirst(first + 1) {
                let run = pieces[second].center.x - pieces[first].center.x
                let rise = pieces[second].center.y - pieces[first].center.y
                guard run != 0,
                    abs(rise) <= min(pieces[first].height, pieces[second].height),
                    abs(rise) <= layoutSlopes.upperBound * abs(run),
                    !pieces[first].overlapsHorizontally(pieces[second])
                else { continue }
                slopes.append(rise / run)
            }
        }
        slopes.sort()
        var best: (count: Int, slope: CGFloat)?
        var start = 0
        for end in slopes.indices {
            while slopes[end] - slopes[start] > layoutSlopeWindow {
                start += 1
            }
            let count = end - start + 1
            let middle = slopes[(start + end) / 2]
            if let current = best,
                count < current.count
                    || (count == current.count && abs(middle) >= abs(current.slope))
            {
                continue
            }
            best = (count, middle)
        }
        guard let best, best.count >= 3, abs(best.slope) >= layoutSlopes.lowerBound else {
            return nil
        }
        return best.slope
    }

    /// The vertical position of a row with the slope of the text taken out.
    private static func levelCenter(of row: [ReceiptSelectableLine], slope: CGFloat) -> CGFloat {
        row.reduce(0) { $0 + $1.center.y - slope * $1.center.x } / CGFloat(row.count)
    }

    private var width: CGFloat {
        (topRight.x + bottomRight.x - topLeft.x - bottomLeft.x) / 2
    }

    private var height: CGFloat {
        (bottomLeft.y + bottomRight.y - topLeft.y - topRight.y) / 2
    }

    /// How far the piece moves down per unit moved right; negative when it climbs.
    private var slope: CGFloat {
        width > 0 ? (topRight.y + bottomRight.y - topLeft.y - bottomLeft.y) / 2 / width : 0
    }

    /// The gap between two centers measured across the text, in heights of the shorter piece.
    ///
    /// Crumpled or angled paper bends a row, so the pair's own slopes count too. The median of
    /// those two and `slope`, the typical one, drops a single badly read slope. When the
    /// pieces sit closer along `layoutSlope`, that distance is used.
    private func rowDistance(
        to other: ReceiptSelectableLine,
        slope: CGFloat,
        layoutSlope: CGFloat?
    ) -> CGFloat {
        let shorter = min(height, other.height)
        guard shorter > 0 else { return .infinity }
        let median = [self.slope, other.slope, slope].sorted()[1]
        return [median, layoutSlope].compactMap { $0 }
            .map { abs(other.center.y - center.y - $0 * (other.center.x - center.x)) / shorter }
            .min() ?? .infinity
    }

    /// True when the pieces cover the same part of a row, beyond a small overlap of their edges.
    private func overlapsHorizontally(_ other: ReceiptSelectableLine) -> Bool {
        let overlap =
            min(center.x + width / 2, other.center.x + other.width / 2)
            - max(center.x - width / 2, other.center.x - other.width / 2)
        return overlap > min(width, other.width) / 4
    }

    /// Maps a line read from a copy of the photo rotated clockwise by
    /// `degrees` (see `ReceiptOCRReader.requestBestOCR`) back onto the photo
    /// as taken, so highlights land on the image the user sees. Corner names
    /// keep following the text, so swipes still run in reading direction.
    public func unrotated(from degrees: Int) -> ReceiptSelectableLine {
        let normalized = ((degrees % 360) + 360) % 360
        func map(_ point: CGPoint) -> CGPoint {
            switch normalized {
            case 90: CGPoint(x: point.y, y: 1 - point.x)
            case 180: CGPoint(x: 1 - point.x, y: 1 - point.y)
            case 270: CGPoint(x: 1 - point.y, y: point.x)
            default: point
            }
        }
        return ReceiptSelectableLine(
            id: id,
            text: text,
            topLeft: map(topLeft),
            topRight: map(topRight),
            bottomRight: map(bottomRight),
            bottomLeft: map(bottomLeft),
            textLineIDs: textLineIDs
        )
    }

    /// Maps a line read from the flattened paper back onto the photo.
    func placed(on paper: ReceiptPaper) -> ReceiptSelectableLine {
        ReceiptSelectableLine(
            id: id,
            text: text,
            topLeft: paper.photoPoint(for: topLeft),
            topRight: paper.photoPoint(for: topRight),
            bottomRight: paper.photoPoint(for: bottomRight),
            bottomLeft: paper.photoPoint(for: bottomLeft),
            textLineIDs: textLineIDs
        )
    }

    /// Creates a line from OCR text, or `nil` when its place in the image is unknown.
    ///
    /// Vision reports corners with the origin at the bottom-left.
    init?(id: Int, line: ReceiptOCRTextLine) {
        guard let corners = line.corners else { return nil }
        func flipped(_ point: CGPoint) -> CGPoint {
            CGPoint(x: point.x, y: 1 - point.y)
        }
        self.init(
            id: id,
            text: line.text,
            topLeft: flipped(corners.topLeft),
            topRight: flipped(corners.topRight),
            bottomRight: flipped(corners.bottomRight),
            bottomLeft: flipped(corners.bottomLeft)
        )
    }
}

/// What the user has highlighted on a receipt photo. A value type so the
/// selection rules can be tested without a view.
public struct ReceiptLineSelection: Equatable, Sendable {
    /// A finger stroke that has not lifted yet. A stroke that starts on a
    /// highlighted line erases; otherwise it highlights.
    public struct Stroke: Equatable, Sendable {
        public var lineID: Int
        public var progress: CGFloat
        public var isErasing: Bool
    }

    public init() {}

    public private(set) var selectedLineIDs: Set<Int> = []
    public private(set) var activeStroke: Stroke?
    /// A Pencil box being drawn, normalized to the image.
    public var drawingBox: CGRect?

    public var isEmpty: Bool {
        selectedLineIDs.isEmpty
    }

    public func isSelected(_ lineID: Int) -> Bool {
        selectedLineIDs.contains(lineID)
    }

    public mutating func toggle(_ lineID: Int) {
        if selectedLineIDs.remove(lineID) == nil {
            selectedLineIDs.insert(lineID)
        }
    }

    public mutating func beginStroke(on lineID: Int, progress: CGFloat) {
        activeStroke = Stroke(
            lineID: lineID,
            progress: progress,
            isErasing: selectedLineIDs.contains(lineID)
        )
    }

    /// Moves the stroke; reaching another line commits the previous one.
    public mutating func moveStroke(to lineID: Int, progress: CGFloat) {
        guard var stroke = activeStroke else {
            beginStroke(on: lineID, progress: progress)
            return
        }
        if stroke.lineID != lineID {
            commit(stroke)
            stroke.lineID = lineID
        }
        stroke.progress = progress
        activeStroke = stroke
    }

    public mutating func endStroke() {
        if let activeStroke {
            commit(activeStroke)
        }
        activeStroke = nil
    }

    public mutating func cancelStroke() {
        activeStroke = nil
    }

    /// Highlights every line whose center sits inside `box` (normalized).
    public mutating func select(linesIn box: CGRect, from lines: [ReceiptSelectableLine]) {
        let normalized = box.standardized
        for line in lines where normalized.contains(line.center) {
            selectedLineIDs.insert(line.id)
        }
    }

    /// Selected line IDs in reading order.
    public func orderedLineIDs(in lines: [ReceiptSelectableLine]) -> [Int] {
        lines.map(\.id).filter(selectedLineIDs.contains)
    }

    /// The OCR text lines behind the selected lines, for `keepingLines`.
    public func textLineIDs(in lines: [ReceiptSelectableLine]) -> [Int] {
        lines.filter { selectedLineIDs.contains($0.id) }.flatMap(\.textLineIDs)
    }

    private mutating func commit(_ stroke: Stroke) {
        if stroke.isErasing {
            selectedLineIDs.remove(stroke.lineID)
        }
        else {
            selectedLineIDs.insert(stroke.lineID)
        }
    }
}

extension ReceiptOCRResult {
    /// Printed rows the user can highlight, positioned on the photo as
    /// taken. Rows are grouped first, while the text is still level.
    public var selectableLines: [ReceiptSelectableLine] {
        ReceiptSelectableLine.rows(from: positionedLines).map(placedOnPhoto)
    }

    /// Every line of ``textLines`` by itself, positioned on the photo as taken, for marking on the
    /// photo what was read.
    ///
    /// ``image`` may be flattened and turned, so positions in ``textLines`` do not fit the photo.
    public var photoLines: [ReceiptSelectableLine] {
        positionedLines.map(placedOnPhoto)
    }

    /// The lines whose place in ``image`` is known, positioned on it.
    private var positionedLines: [ReceiptSelectableLine] {
        textLines.enumerated()
            .compactMap { ReceiptSelectableLine(id: $0.offset, line: $0.element) }
    }

    private func placedOnPhoto(_ line: ReceiptSelectableLine) -> ReceiptSelectableLine {
        let onPaper = line.unrotated(from: rotationDegrees)
        return paper.map(onPaper.placed(on:)) ?? onPaper
    }

    /// The OCR result limited to the given text lines. With none given, the whole receipt is
    /// kept.
    public func keepingLines(_ textLineIDs: [Int]) -> ReceiptOCRResult {
        let kept = Set(textLineIDs)
        guard !kept.isEmpty else { return self }
        let lines = textLines.enumerated().filter { kept.contains($0.offset) }.map(\.element)
        return ReceiptOCRResult(
            image: image,
            textLines: lines,
            score: ReceiptOCRQualityScorer.score(lines),
            rotationDegrees: rotationDegrees,
            paper: paper
        )
    }
}

extension CGPoint {
    fileprivate func interpolated(to other: CGPoint, by fraction: CGFloat) -> CGPoint {
        CGPoint(
            x: x + (other.x - x) * fraction,
            y: y + (other.y - y) * fraction
        )
    }
}
