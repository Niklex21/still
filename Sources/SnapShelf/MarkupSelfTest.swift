import AppKit
import SnapShelfCore

enum MarkupSelfTest {
    static func run(image: CGImage, store: CaptureStore, item: Capture, settings: UserDefaults) throws -> Int {
        var checks = 0
        func expect(_ result: @autoclosure () throws -> Bool, _ message: String) throws {
            guard try result() else { throw SelfTest.Failure(description: message) }
            checks += 1
            print("PASS \(message)")
        }
        let editor = try EditorController(item: item, store: store)
        let canvas = editor.model.canvas!
        let model = editor.model
        editor.window?.contentView?.layoutSubtreeIfNeeded()
        canvas.setFrameSize(CGSize(width: image.width, height: image.height))
        func drag(_ points: [CGPoint], flags: NSEvent.ModifierFlags = []) {
            for (i, p) in points.enumerated() {
                let type: NSEvent.EventType = i == 0 ? .leftMouseDown : i == points.count - 1 ? .leftMouseUp : .leftMouseDragged
                let local = CGPoint(x: canvas.canvasOrigin.x + p.x * canvas.imageScale, y: canvas.canvasOrigin.y + p.y * canvas.imageScale)
                let event = NSEvent.mouseEvent(with: type, location: canvas.convert(local, to: nil), modifierFlags: flags,
                                               timestamp: 0, windowNumber: editor.window?.windowNumber ?? 0, context: nil,
                                               eventNumber: i, clickCount: 1, pressure: 1)!
                if type == .leftMouseDown { canvas.mouseDown(with: event) }
                else if type == .leftMouseDragged { canvas.mouseDragged(with: event) }
                else { canvas.mouseUp(with: event) }
            }
        }
        func pixel(_ x: Int, _ y: Int) throws -> NSColor {
            let bitmap = NSBitmapImageRep(cgImage: try canvas.render())
            guard let value = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { throw Imaging.ImageError.invalid }
            return value
        }
        canvas.choose(.curvedArrow)
        drag([CGPoint(x: 100,y: 150), .init(x: 140,y: 190), .init(x: 260,y: 110),
              .init(x: 310,y: 175), .init(x: 360,y: 175)])
        guard let arrow = canvas.state.marks.first else { throw SelfTest.Failure(description: "Freehand arrow missing") }
        try expect(arrow.tool == .curvedArrow && arrow.points.count >= 5 && canvas.hit(arrow, at: CGPoint(x: 260, y: 110)),
                   "A freehand arrow retains bends and supports selection")
        try expect(pixel(354, 175).greenComponent < 0.75 && pixel(100, 150).greenComponent < 0.75,
                   "Freehand arrow export has a continuous start and pointed tip")
        let restored = try JSONDecoder().decode(Annotation.self, from: JSONEncoder().encode(arrow.archive))
        try expect(Mark(restored)?.points == arrow.points, "The curved arrow remains editable after encoding")
        canvas.undo(nil)
        canvas.choose(.filledRectangle)
        model.rounding = 0.25
        drag([.init(x: 100,y: 110),.init(x: 300,y: 230)])
        try expect(pixel(140, 140).greenComponent < 0.75 && pixel(101, 111).greenComponent > 0.98,
                   "A filled rectangle has solid ink and rounded corners")
        try expect(CapturePreferences(defaults: settings).rectangleRounding == 0.25 &&
                   Mark(canvas.state.marks.first!.archive)?.rounding == 0.25,
                   "Corner choice persists independently in preferences and the individual annotation")
        canvas.setRounding(0, recordUndo: true)
        try expect(pixel(102,112).greenComponent < 0.75, "The corner slider can square off the rectangle just drawn")
        canvas.undo(nil)
        try expect(canvas.state.marks.first?.rounding == 0.25, "Undo restores the rectangle radius")
        canvas.undo(nil)
        let words = [TextRegion(text: "one", rect: .init(x: 100,y: 120,width: 55,height: 26)),
                     TextRegion(text: "two", rect: .init(x: 164,y: 120,width: 52,height: 26)),
                     TextRegion(text: "three", rect: .init(x: 100,y: 170,width: 65,height: 26))]
        canvas.regions = words; canvas.choose(.highlight)
        drag([.init(x: 118,y: 178), .init(x: 140,y: 150), .init(x: 123,y: 131)])
        try expect(canvas.state.marks.count == 2 && pixel(113, 130).blueComponent < 0.90 &&
                   pixel(113, 156).blueComponent > 0.98 && pixel(200, 182).blueComponent > 0.98,
                   "Dragging backwards highlights only the selected word runs, leaving interline space intact")
        canvas.undo(nil)
        try expect(canvas.state.marks.isEmpty, "One undo removes all lines from a text effect")
        canvas.regions = words; canvas.choose(.focus)
        drag([.init(x: 125,y: 130), .init(x: 125,y: 130)])
        try expect(pixel(125, 130).redComponent > 0.98 && pixel(300, 130).redComponent < 0.80,
                   "Clicking a word focuses it and dims only the surrounding content")
        canvas.undo(nil)
        canvas.regions = words; canvas.choose(.blur)
        drag([.init(x: 110,y: 130), .init(x: 202,y: 183)], flags: .option)
        try expect(canvas.state.marks.count == 1 && abs(canvas.state.marks[0].rect.width - 92) < 1,
                   "Option-drag bypasses word snapping for arbitrary blur regions")
        canvas.undo(nil)
        canvas.regions = words
        drag([.init(x: 20,y: 105), .init(x: 100,y: 220)])
        try expect(pixel(61, 130).redComponent < 0.96 && pixel(190, 130).redComponent > 0.98,
                   "Blur softens a sharp boundary only within the requested area")
        canvas.state.marks.insert(Mark(tool: .redact, points: [.init(x: 40,y: 110),.init(x: 80,y: 185)],
                                       color: .black, width: 1), at: 0)
        try expect(pixel(63, 130).redComponent == 0 && pixel(63, 130).alphaComponent == 1,
                   "Blurring over a blackout never reveals original pixels")
        return checks
    }
}
