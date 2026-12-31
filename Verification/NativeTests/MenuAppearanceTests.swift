import AppKit
import BarSpaceCore
import Testing

@Suite("菜单栏实绘与尺寸", .serialized)
@MainActor struct MenuAppearanceTests {
    private func only(_ id: PluginID) -> Preferences {
        var p = Preferences()
        p.pairs = []
        for plugin in PluginID.metrics { p.show(plugin, at: .menu, plugin == id) }
        if id == .battery { p.singles[id]?.dial.hideText = true }
        else { p.singles[id]?.hideText = true }
        return p
    }

    private func bounds(_ image: NSImage, scale: Int = 2, clearBand: Range<Int>? = nil) throws -> CGRect {
        let w = Int(image.size.width) * scale, h = Int(image.size.height) * scale
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 4 * w, bitsPerPixel: 32))
        let context = try #require(NSGraphicsContext(bitmapImageRep: bitmap))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        image.draw(in: CGRect(origin: .zero, size: image.size))
        NSGraphicsContext.restoreGraphicsState()
        let bytes = try #require(bitmap.bitmapData)
        var box = CGRect.null
        var bandInk = 0
        for y in 0..<h {
            for x in 0..<w where bytes[(y * w + x) * 4 + 3] > 16 {
                if clearBand?.contains(y) == true { bandInk += 1 }
                box = box.union(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
        #expect(bandInk == 0)
        try #require(!box.isNull)
        return box
    }

    @Test func solitaryMarksStayCentered() throws {
        _ = NSApplication.shared
        var sample = Readings()
        sample.battery.state = .charging
        sample[.level] = 100
        for id in [PluginID.battery, .cpu, .memory, .disk] {
            var p = only(id)
            for extra in [0, 1, 24, 144] {
                p.extraWidth = extra
                let art = BarDrawing(p, sample, History())
                let image = art.image()
                let width = image.size.width
                let ink = try bounds(image)
                let left = ink.minX, right = 2 * width - ink.maxX
                print("MenuInk", id.rawValue, "extra", extra, "pt", width, "2x", ink, "padding", left, right)
                #expect(width == art.geometry.minimumWidth + CGFloat(extra))
                #expect(abs(left - right) <= 1)
                #expect(art.geometry.cell(for: id)?.frame.midX == width / 2)
                if id == .battery {
                    #expect(width == CGFloat(22 + extra))
                    #expect(ink.width == 40)
                    // No live NSStatusItem. Vary simulated host padding independently of extraWidth.
                    for padding in [0, 12, 13] {
                        let button = NSStatusBarButton(frame: CGRect(x: 0, y: 0, width: width + CGFloat(padding), height: 24))
                        button.imagePosition = .imageOnly
                        button.imageScaling = .scaleNone
                        button.image = image
                        let content = art.geometry.artwork(in: button)
                        let actual = try #require(button.cell?.imageRect(forBounds: button.bounds))
                        print("MenuButton", button.bounds, "cell", actual, "content", content)
                        #expect(actual == content)
                        #expect(content.size == art.geometry.size)
                        #expect(abs(content.midX - button.bounds.midX) <= 0.5)
                        let anchor = art.geometry.anchor(art.geometry.cell(for: id), in: content)
                        #expect(anchor.midX == content.midX)
                    }
                }
            }
        }
    }

    @Test func fontMetricsFollowTheResolvedFontEvenAfterCacheReuse() throws {
        var p = only(.network)
        p.singles[.network]?.first = .upload
        p.singles[.network]?.second = nil
        p.singles[.network]?.mark = .hidden
        p.singles[.network]?.hideText = false
        p.networkWidth = .fitted
        var sample = Readings()
        sample[.upload] = 111_000
        let text = sample.string(.upload, mode: .compact) as NSString
        for face in ReadingFace.allCases + [.system] {
            for weight in ReadingWeight.allCases {
                for digits in [true, false] {
                    for size: Double? in [nil, 8, 10.5, 12] {
                        p.menuAppearance.face = face
                        p.menuAppearance.weight = weight
                        p.menuAppearance.pointSize = size
                        p.menuAppearance.monospacedDigits = digits
                        let font = p.menuAppearance.readingFont(12)
                        let measured = ceil(text.size(withAttributes: [.font: font]).width)
                        let art = BarDrawing(p, sample, History())
                        #expect(art.geometry.size.width == max(12, measured) + 2)
                        let ink = try bounds(art.image())
                        #expect(ink.minX > 0 && ink.maxX < 2 * art.geometry.size.width)
                        #expect(ink.minY > 0 && ink.maxY < 44)
                    }
                }
            }
        }
    }

    @Test func maximumSizesRespectRowsAlignmentAndHitTargets() throws {
        var p = only(.cpu)
        p.show(.memory, at: .menu, true)
        p.pairs = [Pair(.cpu, .memory)]
        p.menuAppearance.weight = .bold
        p.menuAppearance.pointSize = 12
        p.menuAppearance.iconSize = 20
        p.extraWidth = 24
        p.markGap = 8
        var sample = Readings()
        sample[.cpuLoad] = 100
        sample[.memoryLoad] = 100
        for face in ReadingFace.allCases {
            p.menuAppearance.face = face
            for gap in [0, 4] {
                p.menuAppearance.lineGap = gap
                var centers: [CGFloat] = []
                for alignment in [ReadingAlignment.leading, .center, .trailing] {
                    p.menuAppearance.alignment = alignment
                    let art = BarDrawing(p, sample, History())
                    let cell = try #require(art.geometry.cell(for: .cpu))
                    let ink = try bounds(art.image())
                    centers.append(ink.midX)
                    #expect(ink.minX > 0 && ink.maxX < art.geometry.size.width * 2)
                    #expect(ink.minY > 0 && ink.maxY < 44)
                    #expect(try bounds(art.image(preview: true, zoom: 2), scale: 1) == ink)
                    for y: CGFloat in [0, 10.99, 11, 21.99] {
                        let id: PluginID = y < 11 ? .cpu : .memory
                        let point = CGPoint(x: cell.frame.midX, y: y)
                        #expect(art.geometry.hit(point)?.plugin(at: y) == id)
                        #expect(cell.rect(of: id).contains(point))
                    }
                }
                #expect(centers[0] < centers[1] && centers[1] < centers[2])
            }
        }
    }

    @Test func dialIsCenteredAtEverySizeAndIndependentFromIsland() throws {
        var p = only(.battery)
        p.singles[.battery]?.dial.center = .field(.level)
        p.singles[.battery]?.dial.inner = .field(.health)
        var sample = Readings()
        sample[.level] = 100
        sample[.health] = 95
        func wing() throws -> Data {
            let item = IslandContent(.battery, mark: .rings, iconOnly: true)
            let art = IslandWingArt(item, prefs: p, readings: sample, history: History())
            let image: NSImage? = if case .drawing(let image) = art.graphic { image } else { nil }
            return try #require(image?.tiffRepresentation)
        }
        let original = try wing()
        p.extraWidth = 15
        p.menuAppearance.face = .monospaced
        p.menuAppearance.weight = .bold
        p.menuAppearance.pointSize = 12
        p.menuAppearance.alignment = .trailing
        for size in 8...20 {
            p.menuAppearance.iconSize = size
            let art = BarDrawing(p, sample, History())
            let ink = try bounds(art.image())
            #expect(ink.midX == art.geometry.size.width)
            #expect(abs(ink.width - CGFloat(2 * size)) <= 1)
            #expect(try wing() == original)
        }
    }

    @Test func stackedNetworkReservesOrFitsWithTheSameFontAndSpacing() throws {
        var prefs = only(.network)
        prefs.singles[.network]?.hideText = false
        prefs.menuAppearance.face = .monospaced
        prefs.menuAppearance.weight = .bold
        prefs.menuAppearance.pointSize = 12
        prefs.menuAppearance.lineGap = 4
        var sample = Readings()
        sample[.upload] = 1_000
        sample[.download] = 9_000
        prefs.markGap = 0
        let tight = BarDrawing(prefs, sample, History())
        prefs.markGap = 8
        let reserved = BarDrawing(prefs, sample, History())
        #expect(reserved.geometry.size.width == tight.geometry.size.width + 8)
        prefs.networkWidth = .fitted
        var fitted = BarDrawing(prefs, sample, History())
        #expect(fitted.geometry.size.width < reserved.geometry.size.width)
        for speed in [99_000.0, 100_000, 999_000, 1_000_000] {
            sample[.download] = speed
            fitted.refresh(sample, History())
            #expect(BarDrawing(prefs, sample, History()).geometry == fitted.geometry)
            #expect(BarDrawing(reserved.prefs, sample, History()).geometry == reserved.geometry)
            let ink = try bounds(fitted.image(), clearBand: 19..<25)
            #expect(ink.minY > 0 && ink.maxY < 44)
            #expect(ink.minX > 0 && ink.maxX < 2 * fitted.geometry.size.width)
        }
    }
}
