import SwiftUI
import UIKit

/// The small pictures on the page of the wait. Core Animation's own layers, one for each: when one comes nothing is laid out, and iOS fades
/// it in by itself.
struct ReadyTiles: View {
    let wall: ReadyWall
    let space: ReadySpace
    @State private var grid = ReadyGrid()
    @Environment(\.accessibilityReduceMotion) private var isReduced

    var body: some View {
        TileLayers(tiles: wall.tiles, grid: grid, isCalm: isReduced || ProcessInfo.processInfo.isLowPowerModeEnabled, wall: wall)
            .frame(width: space.size.width, height: space.size.height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: space, initial: true) {
                grid = ReadyGrid(space)
                wall.room = grid.order.count
            }
    }
}

private struct TileLayers: UIViewRepresentable {
    let tiles: [CGImage]
    let grid: ReadyGrid
    let isCalm: Bool
    let wall: ReadyWall

    func makeUIView(context: Context) -> TileWall { TileWall() }
    func updateUIView(_ view: TileWall, context: Context) {
        view.show(tiles, grid, isCalm: isCalm)
        #if DEBUG
        let count = view.count, wall = self.wall
        // Not while the views are being updated.
        if TestArguments().countsEmpty { Task { @MainActor in if wall.hanging != count { wall.hanging = count } } }
        #endif
    }
}

private final class TileWall: UIView {
    private var grid = ReadyGrid()
    private var hanging = ReadyHanging()
    private var pictures: [CALayer] = []
    var count: Int { pictures.filter { !$0.isHidden && $0.contents != nil && $0.opacity > 0 }.count }

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        clipsToBounds = true
        accessibilityElementsHidden = true
        accessibilityIgnoresInvertColors = true
    }

    required init?(coder: NSCoder) { nil }

    /// `isCalm`: all that have come fade in together, and quickly.
    func show(_ tiles: [CGImage], _ new: ReadyGrid, isCalm: Bool) {
        guard !new.frames.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        if new.frames != grid.frames {
            // Another window: each takes its place anew.
            hanging = ReadyHanging()
            hanging.hang(pictures.count, in: new.order)
        }
        if new.frames != grid.frames || new.lights != grid.lights {
            for (at, picture) in pictures.enumerated() {
                picture.removeAllAnimations()
                picture.isHidden = at >= hanging.places.count
                guard !picture.isHidden else { continue }
                picture.frame = new.frames[hanging.places[at]]
                picture.opacity = Float(new.lights[hanging.places[at]])
            }
        }
        grid = new

        hanging.hang(tiles.count, in: new.order)
        let first = pictures.count, end = min(tiles.count, hanging.places.count)
        guard first < end else { return }
        for at in first..<end {
            let picture = CALayer(), place = hanging.places[at]
            picture.contents = tiles[at]
            picture.contentsGravity = .resizeAspectFill
            picture.masksToBounds = true
            picture.frame = new.frames[place]
            picture.opacity = Float(new.lights[place])
            layer.addSublayer(picture)

            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = new.lights[place]
            fade.duration = isCalm ? 0.2 : 0.5
            // Many at once come one after the other, within a moment. None is there before its turn.
            if !isCalm { fade.beginTime = CACurrentMediaTime() + min(0.5, Double(at - first) * 0.02) }
            fade.fillMode = .backwards
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            picture.add(fade, forKey: "fade")
            pictures.append(picture)
        }
    }
}
