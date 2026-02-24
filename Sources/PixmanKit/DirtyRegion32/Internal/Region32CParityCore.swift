enum Region32CParityCore {
    typealias OverlapProc = (
        _ region: inout CRegion32,
        _ r1: CRectsView,
        _ r1Start: Int,
        _ r1End: Int,
        _ r2: CRectsView,
        _ r2Start: Int,
        _ r2End: Int,
        _ y1: Int32,
        _ y2: Int32
    ) -> Bool

    @discardableResult
    @inline(__always)
    static func breakRegion(_ region: inout CRegion32) -> Bool {
        region.extents = .empty
        region.dataState = .brokenData
        return false
    }

    @discardableResult
    @inline(__always)
    static func copyRegion(_ dst: inout CRegion32, _ src: CRegion32) -> Bool {
        dst.extents = src.extents

        switch src.dataState {
        case .singleInline, .emptyData, .brokenData:
            dst.dataState = src.dataState
            return true
        case let .heapData(payload):
            guard let copied = payload.clone(trimTo: payload.numRects, rectCount: payload.numRects) else {
                return breakRegion(&dst)
            }
            dst.dataState = .heapData(copied)
            return true
        }
    }

    @discardableResult
    @inline(__always)
    static func rectAlloc(_ region: inout CRegion32, _ requestedRects: Int) -> Bool {
        guard requestedRects >= 0 else {
            return breakRegion(&region)
        }

        var n = requestedRects

        switch region.dataState {
        case .singleInline:
            n += 1
            if n < 1 {
                return breakRegion(&region)
            }

            guard let payload = CRegionHeapData(size: n, numRects: 1) else {
                return breakRegion(&region)
            }
            payload[0] = region.extents
            region.dataState = .heapData(payload)
            return true

        case .emptyData, .brokenData:
            guard let payload = CRegionHeapData(size: n, numRects: 0) else {
                return breakRegion(&region)
            }
            region.dataState = .heapData(payload)
            return true

        case let .heapData(existing):
            if n == 1 {
                n = existing.numRects
                if n > 500 {
                    n = 250
                }
            }

            n += existing.numRects
            if n < existing.numRects {
                return breakRegion(&region)
            }

            if n > existing.size {
                if !existing.reallocate(to: n) {
                    return breakRegion(&region)
                }
            }

            return true
        }
    }

    @inline(__always)
    private static func downsize(_ region: inout CRegion32, _ numRects: Int) {
        guard case let .heapData(payload) = region.dataState else {
            return
        }

        if numRects < (payload.size >> 1), payload.size > 50 {
            _ = payload.reallocate(to: numRects)
        }
    }

    @inline(__always)
    private static func appendRawRegionRects(
        _ region: inout CRegion32,
        _ rects: CRectsView,
        _ start: Int,
        _ end: Int
    ) -> Bool {
        let newRects = end - start
        if newRects <= 0 {
            return true
        }

        if !ensureCapacityForAppend(&region, additional: newRects) {
            return false
        }

        guard case let .heapData(payload) = region.dataState else {
            return breakRegion(&region)
        }

        let dst = payload.mutableBaseAddress
        var top = payload.numRects
        for index in start ..< end {
            dst[top] = rects[index]
            top += 1
        }
        payload.numRects = top
        return true
    }

    @inline(__always)
    private static func ensureCapacityForAppend(
        _ region: inout CRegion32,
        additional: Int
    ) -> Bool {
        switch region.dataState {
        case let .heapData(payload):
            if payload.numRects + additional > payload.size {
                return rectAlloc(&region, additional)
            }
            return true
        case .singleInline, .emptyData, .brokenData:
            return rectAlloc(&region, additional)
        }
    }

    @inline(__always)
    private static func findBand(
        _ rects: CRectsView,
        _ start: Int,
        _ end: Int
    ) -> (bandEnd: Int, y1: Int32) {
        let y1 = rects[start].y1
        var bandEnd = start + 1
        while bandEnd != end, rects[bandEnd].y1 == y1 {
            bandEnd += 1
        }
        return (bandEnd, y1)
    }

    @inline(__always)
    private static func newRect(
        _ region: inout CRegion32,
        nextRectIndex: inout Int,
        x1: Int32,
        y1: Int32,
        x2: Int32,
        y2: Int32
    ) -> Bool {
        let heap: CRegionHeapData
        switch region.dataState {
        case let .heapData(existing):
            if existing.numRects == existing.size {
                if !rectAlloc(&region, 1) {
                    return false
                }
                nextRectIndex = region.numRects()
                guard case let .heapData(payload) = region.dataState else {
                    return breakRegion(&region)
                }
                heap = payload
            } else {
                heap = existing
            }
        case .singleInline, .emptyData, .brokenData:
            if !rectAlloc(&region, 1) {
                return false
            }
            nextRectIndex = region.numRects()
            guard case let .heapData(payload) = region.dataState else {
                return breakRegion(&region)
            }
            heap = payload
        }

        if nextRectIndex >= heap.size {
            return breakRegion(&region)
        }

        heap.mutableBaseAddress[nextRectIndex] = CBox32(x1: x1, y1: y1, x2: x2, y2: y2)
        nextRectIndex += 1
        heap.numRects += 1
        if heap.numRects > heap.size {
            return breakRegion(&region)
        }
        return true
    }

    @inline(__always)
    static func appendNonOverlappingBand(
        _ region: inout CRegion32,
        _ rects: CRectsView,
        _ start: Int,
        _ end: Int,
        _ y1: Int32,
        _ y2: Int32
    ) -> Bool {
        let newRects = end - start
        if newRects == 0 || y1 >= y2 {
            return true
        }

        if !ensureCapacityForAppend(&region, additional: newRects) {
            return false
        }

        guard case let .heapData(payload) = region.dataState else {
            return breakRegion(&region)
        }

        let dst = payload.mutableBaseAddress
        var top = payload.numRects
        for index in start ..< end {
            let source = rects[index]
            dst[top] = CBox32(x1: source.x1, y1: y1, x2: source.x2, y2: y2)
            top += 1
        }
        payload.numRects = top
        return true
    }

    @inline(__always)
    static func coalesce(_ region: inout CRegion32, prevStart: Int, curStart: Int) -> Int {
        guard case let .heapData(payload) = region.dataState else {
            return curStart
        }

        let bandRects = curStart - prevStart
        if bandRects == 0 {
            return curStart
        }

        if bandRects != payload.numRects - curStart {
            return curStart
        }

        let ptr = payload.mutableBaseAddress
        if ptr[prevStart].y2 != ptr[curStart].y1 {
            return curStart
        }

        for offset in 0 ..< bandRects {
            let lhs = ptr[prevStart + offset]
            let rhs = ptr[curStart + offset]
            if lhs.x1 != rhs.x1 || lhs.x2 != rhs.x2 {
                return curStart
            }
        }

        let y2 = ptr[curStart].y2
        payload.numRects -= bandRects

        for offset in 0 ..< bandRects {
            let target = curStart - 1 - offset
            var rect = ptr[target]
            rect.y2 = y2
            ptr[target] = rect
        }
        return prevStart
    }

    @inline(__always)
    private static func coalesceMacro(
        _ region: inout CRegion32,
        prevBand: inout Int,
        curBand: Int
    ) {
        let numRects = region.numRects()
        if curBand - prevBand == numRects - curBand {
            prevBand = coalesce(&region, prevStart: prevBand, curStart: curBand)
        } else {
            prevBand = curBand
        }
    }

    @inline(__always)
    static func regionUnionOverlap(
        _ region: inout CRegion32,
        _ r1: CRectsView,
        _ r1Start: Int,
        _ r1End: Int,
        _ r2: CRectsView,
        _ r2Start: Int,
        _ r2End: Int,
        _ y1: Int32,
        _ y2: Int32
    ) -> Bool {
        if y1 >= y2 || r1Start == r1End || r2Start == r2End {
            return true
        }

        var i = r1Start
        var j = r2Start
        var nextRect = region.numRects()
        var x1: Int32
        var x2: Int32

        if r1[i].x1 < r2[j].x1 {
            x1 = r1[i].x1
            x2 = r1[i].x2
            i += 1
        } else {
            x1 = r2[j].x1
            x2 = r2[j].x2
            j += 1
        }

        @inline(__always)
        func mergeRect(_ source: CBox32, x1: inout Int32, x2: inout Int32) -> (append: Bool, startX1: Int32, startX2: Int32) {
            if source.x1 <= x2 {
                var updatedX2 = x2
                if updatedX2 < source.x2 {
                    updatedX2 = source.x2
                }
                x2 = updatedX2
                return (false, 0, 0)
            }
            let outX1 = x1
            let outX2 = x2
            x1 = source.x1
            x2 = source.x2
            return (true, outX1, outX2)
        }

        while i != r1End, j != r2End {
            if r1[i].x1 < r2[j].x1 {
                let result = mergeRect(r1[i], x1: &x1, x2: &x2)
                if result.append,
                   !newRect(&region, nextRectIndex: &nextRect, x1: result.startX1, y1: y1, x2: result.startX2, y2: y2)
                {
                    return false
                }
                i += 1
            } else {
                let result = mergeRect(r2[j], x1: &x1, x2: &x2)
                if result.append,
                   !newRect(&region, nextRectIndex: &nextRect, x1: result.startX1, y1: y1, x2: result.startX2, y2: y2)
                {
                    return false
                }
                j += 1
            }
        }

        while i != r1End {
            let result = mergeRect(r1[i], x1: &x1, x2: &x2)
            if result.append,
               !newRect(&region, nextRectIndex: &nextRect, x1: result.startX1, y1: y1, x2: result.startX2, y2: y2)
            {
                return false
            }
            i += 1
        }

        while j != r2End {
            let result = mergeRect(r2[j], x1: &x1, x2: &x2)
            if result.append,
               !newRect(&region, nextRectIndex: &nextRect, x1: result.startX1, y1: y1, x2: result.startX2, y2: y2)
            {
                return false
            }
            j += 1
        }

        return newRect(&region, nextRectIndex: &nextRect, x1: x1, y1: y1, x2: x2, y2: y2)
    }

    static func pixmanOp(
        _ newReg: inout CRegion32,
        _ reg1: CRegion32,
        _ reg2: CRegion32,
        overlapFunc: OverlapProc,
        appendNon1: Bool,
        appendNon2: Bool
    ) -> Bool {
        if reg1.isNar() || reg2.isNar() {
            return breakRegion(&newReg)
        }

        var detachedOldData: CRegionHeapData?
        if case let .heapData(currentHeap) = newReg.dataState {
            let aliasesReg1 = reg1.heapData === currentHeap && reg1.numRects() > 1
            let aliasesReg2 = reg2.heapData === currentHeap && reg2.numRects() > 1
            if aliasesReg1 || aliasesReg2 {
                detachedOldData = currentHeap
                newReg.dataState = .emptyData
            }
        }

        let r1Rects = reg1.rectsView()
        let r2Rects = reg2.rectsView()
        var r1 = 0
        var r2 = 0
        let r1End = r1Rects.count
        let r2End = r2Rects.count

        if r1 == r1End || r2 == r2End {
            return breakRegion(&newReg)
        }

        var newSize = max(r1End, r2End)
        newSize <<= 1

        if case let .heapData(payload) = newReg.dataState {
            payload.numRects = 0
        } else {
            newReg.dataState = .emptyData
        }

        if newSize > newReg.size() {
            if !rectAlloc(&newReg, newSize) {
                return false
            }
        }

        var ybot = min(r1Rects[r1].y1, r2Rects[r2].y1)
        var prevBand = 0

        while r1 != r1End, r2 != r2End {
            let r1Band = findBand(r1Rects, r1, r1End)
            let r2Band = findBand(r2Rects, r2, r2End)
            let r1BandEnd = r1Band.bandEnd
            let r2BandEnd = r2Band.bandEnd
            let r1y1 = r1Band.y1
            let r2y1 = r2Band.y1
            var ytop: Int32

            if r1y1 < r2y1 {
                if appendNon1 {
                    let top = max(r1y1, ybot)
                    let bot = min(r1Rects[r1].y2, r2y1)
                    if top != bot {
                        let curBand = newReg.numRects()
                        if !appendNonOverlappingBand(&newReg, r1Rects, r1, r1BandEnd, top, bot) {
                            return false
                        }
                        coalesceMacro(&newReg, prevBand: &prevBand, curBand: curBand)
                    }
                }
                ytop = r2y1
            } else if r2y1 < r1y1 {
                if appendNon2 {
                    let top = max(r2y1, ybot)
                    let bot = min(r2Rects[r2].y2, r1y1)
                    if top != bot {
                        let curBand = newReg.numRects()
                        if !appendNonOverlappingBand(&newReg, r2Rects, r2, r2BandEnd, top, bot) {
                            return false
                        }
                        coalesceMacro(&newReg, prevBand: &prevBand, curBand: curBand)
                    }
                }
                ytop = r1y1
            } else {
                ytop = r1y1
            }

            ybot = min(r1Rects[r1].y2, r2Rects[r2].y2)
            if ybot > ytop {
                let curBand = newReg.numRects()
                if !overlapFunc(&newReg, r1Rects, r1, r1BandEnd, r2Rects, r2, r2BandEnd, ytop, ybot) {
                    return false
                }
                coalesceMacro(&newReg, prevBand: &prevBand, curBand: curBand)
            }

            if r1Rects[r1].y2 == ybot {
                r1 = r1BandEnd
            }
            if r2Rects[r2].y2 == ybot {
                r2 = r2BandEnd
            }
        }

        if r1 != r1End, appendNon1 {
            let r1Band = findBand(r1Rects, r1, r1End)
            let curBand = newReg.numRects()
            if !appendNonOverlappingBand(&newReg, r1Rects, r1, r1Band.bandEnd, max(r1Band.y1, ybot), r1Rects[r1].y2) {
                return false
            }
            coalesceMacro(&newReg, prevBand: &prevBand, curBand: curBand)
            if !appendRawRegionRects(&newReg, r1Rects, r1Band.bandEnd, r1End) {
                return false
            }
        } else if r2 != r2End, appendNon2 {
            let r2Band = findBand(r2Rects, r2, r2End)
            let curBand = newReg.numRects()
            if !appendNonOverlappingBand(&newReg, r2Rects, r2, r2Band.bandEnd, max(r2Band.y1, ybot), r2Rects[r2].y2) {
                return false
            }
            coalesceMacro(&newReg, prevBand: &prevBand, curBand: curBand)
            if !appendRawRegionRects(&newReg, r2Rects, r2Band.bandEnd, r2End) {
                return false
            }
        }

        let rectCount = newReg.numRects()
        if rectCount == 0 {
            newReg.dataState = .emptyData
        } else if rectCount == 1 {
            if case let .heapData(payload) = newReg.dataState {
                newReg.extents = payload[0]
            }
            newReg.dataState = .singleInline
        } else {
            downsize(&newReg, rectCount)
        }

        _ = detachedOldData
        return true
    }

    static func union(
        _ newReg: inout CRegion32,
        _ reg1: CRegion32,
        _ reg2: CRegion32,
        sameObject: Bool = false
    ) -> Bool {
        if sameObject {
            return copyRegion(&newReg, reg1)
        }

        if reg1.isNil() {
            if reg1.isNar() {
                return breakRegion(&newReg)
            }
            return copyRegion(&newReg, reg2)
        }

        if reg2.isNil() {
            if reg2.isNar() {
                return breakRegion(&newReg)
            }
            return copyRegion(&newReg, reg1)
        }

        if case .singleInline = reg1.dataState,
           CBox32.subsumes(reg1.extents, reg2.extents)
        {
            return copyRegion(&newReg, reg1)
        }

        if case .singleInline = reg2.dataState,
           CBox32.subsumes(reg2.extents, reg1.extents)
        {
            return copyRegion(&newReg, reg2)
        }

        if !pixmanOp(
            &newReg,
            reg1,
            reg2,
            overlapFunc: regionUnionOverlap,
            appendNon1: true,
            appendNon2: true
        ) {
            return false
        }

        newReg.extents = CBox32(
            x1: min(reg1.extents.x1, reg2.extents.x1),
            y1: min(reg1.extents.y1, reg2.extents.y1),
            x2: max(reg1.extents.x2, reg2.extents.x2),
            y2: max(reg1.extents.y2, reg2.extents.y2)
        )

        return true
    }

    static func unionRect(
        _ dest: inout CRegion32,
        _ source: CRegion32,
        x: Int32,
        y: Int32,
        width: UInt32,
        height: UInt32
    ) -> Bool {
        let rect = CBox32(
            x1: x,
            y1: y,
            x2: CBox32.cCompatibleAdd(x, width),
            y2: CBox32.cCompatibleAdd(y, height)
        )

        if !rect.isGoodRect {
            return copyRegion(&dest, source)
        }

        let region = CRegion32.single(rect)
        return union(&dest, source, region, sameObject: false)
    }

    static func unionBox(
        _ dest: inout CRegion32,
        _ source: CRegion32,
        box: CBox32
    ) -> Bool {
        if !box.isGoodRect {
            return copyRegion(&dest, source)
        }

        return union(&dest, source, CRegion32.single(box), sameObject: false)
    }

    static func unionRectInPlace(
        _ region: inout CRegion32,
        x: Int32,
        y: Int32,
        width: UInt32,
        height: UInt32
    ) -> Bool {
        let source = region
        return unionRect(&region, source, x: x, y: y, width: width, height: height)
    }

    static func unionBoxInPlace(
        _ region: inout CRegion32,
        box: CBox32
    ) -> Bool {
        let source = region
        return unionBox(&region, source, box: box)
    }
}
