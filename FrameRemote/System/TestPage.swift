#if DEBUG
import SwiftUI

/// Not a part of the app: a page to look at and to touch, opened with "-testPage". It answers what no documentation says, before
/// screens are built on it.
///
/// Now: do taps reach a picture that lies under the upper bar, and the menu in that bar? Can the picture alone be enlarged, and
/// pulled down while it is not? Collection: does a serif title stand in the row of the bar's buttons? All four tabs, on the iPhone
/// Duo: what stands in the column in each pose, what gives way when there is little room, and does anything jump when it bends?
struct TestPage: View {
    @State private var isAlone = false
    @Namespace private var places

    var body: some View {
        TabView {
            NavigationStack { picture.navigationBarTitleDisplayMode(.inline).toolbar { add } }
                .tabItem { Label("Now", systemImage: "photo.artframe") }
            NavigationStack { list }
                .tabItem { Label("Collection", systemImage: "square.grid.2x2") }
            // These two differ only in who gives way in the column: the buttons, which is what iOS does by itself, or the tabs.
            NavigationStack { Folds(name: "Tabs first").bars(items) }
                .tabItem { Label("Games", systemImage: "gamecontroller") }
            NavigationStack { Folds(name: "Buttons first").bars(items).buttonsBeforeTabs() }
                .tabItem { Label("Frame", systemImage: "slider.horizontal.3") }
        }
        .fullScreenCover(isPresented: $isAlone) {
            Zooming { isAlone = false }.ignoresSafeArea().growing(from: "picture", in: places)
        }
    }

    private var add: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu("Add", systemImage: "plus") {
                Button("Photo or Video", systemImage: "photo") {}
                Button("Note", systemImage: "pencil") {}
            }
        }
    }

    /// Up to the upper edge of the screen, so that the bar lies over it.
    private var picture: some View {
        VStack {
            Button { isAlone = true } label: { Chequers().aspectRatio(9 / 16, contentMode: .fit) }
                .buttonStyle(.plain)
                .growthStart("picture", in: places)
                .accessibilityIdentifier("test.picture")
            Text("Under the bar")
        }
        .ignoresSafeArea(edges: .top)
    }

    private var list: some View {
        List(0..<40, id: \.self) { Text("Row \($0)") }
            .refreshable { try? await Task.sleep(for: .seconds(2)) }
            .serifTitle("Collection")
            .toolbar { add }
    }

    private var items: [BarItem] {
        [
            BarItem(title: "Add", symbol: "plus", place: .pinned) {},
            BarItem(title: "Previous", symbol: "chevron.backward") {},
            BarItem(title: "Less often", symbol: "hand.thumbsdown") {},
            BarItem(title: "Take down", symbol: "archivebox", isImportant: true) {},
            BarItem(title: "More often", symbol: "heart", isOn: true) {},
            BarItem(title: "Next", symbol: "chevron.forward", isImportant: true) {},
        ]
    }
}

/// Something to see: where it is cut, and how far it is enlarged.
private struct Chequers: View {
    var body: some View {
        Canvas { context, size in
            let side = size.width / 9
            for row in 0..<16 {
                for column in 0..<9 where (row + column).isMultiple(of: 2) {
                    let square = CGRect(x: CGFloat(column) * side, y: CGFloat(row) * side, width: side, height: side)
                    context.fill(Path(square), with: .color(Color(hue: Double(row) / 16, saturation: 0.6, brightness: 0.8)))
                }
            }
        }
        .background(.gray)
    }
}

/// A type with a name, because a stored property cannot have one that ends in "some View".
private struct Upright: View {
    var body: some View { Chequers().aspectRatio(9 / 16, contentMode: .fit) }
}

/// A scroll view that enlarges, in a cover that can be pulled down.
private struct Zooming: UIViewRepresentable {
    let close: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(close: close) }

    func makeUIView(context: Context) -> UIScrollView {
        let view = UIScrollView()
        view.backgroundColor = .black
        view.delegate = context.coordinator
        view.maximumZoomScale = 3
        view.accessibilityIdentifier = "test.alone"
        let picture = context.coordinator.picture
        picture.view.backgroundColor = .clear
        picture.view.frame = view.bounds
        picture.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(picture.view)
        let twice = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.enlarge(_:)))
        twice.numberOfTapsRequired = 2
        view.addGestureRecognizer(twice)
        let once = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.leave))
        once.require(toFail: twice)
        view.addGestureRecognizer(once)
        return view
    }

    func updateUIView(_ view: UIScrollView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, UIScrollViewDelegate {
        let picture = UIHostingController(rootView: Upright())
        private let close: () -> Void

        init(close: @escaping () -> Void) { self.close = close }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture.view }

        @objc func enlarge(_ tap: UITapGestureRecognizer) {
            guard let view = tap.view as? UIScrollView else { return }
            view.setZoomScale(view.zoomScale > 1 ? 1 : 2, animated: true)
        }

        @objc func leave() { close() }
    }
}

/// The free part of the screen, with the fold drawn into it, and the numbers that a picture alone does not tell.
private struct Folds: View {
    let name: String
    @Environment(\.columnEdge) private var columnEdge

    var body: some View {
        GeometryReader { proxy in
            let folds = proxy.folds
            ZStack(alignment: .topLeading) {
                Rectangle().stroke(.green, lineWidth: 2)
                ForEach(folds.indices, id: \.self) { at in
                    let place = folds[at].frame
                    Rectangle().fill(.red.opacity(folds[at].isActive ? 0.6 : 0.3))
                        .frame(width: place.width, height: place.height)
                        .offset(x: place.minX, y: place.minY)
                }
                VStack(alignment: .leading) {
                    Text(name).font(.headline)
                    Text("Free: \(text(CGRect(origin: .zero, size: proxy.size)))")
                    Text("Folds: \(folds.map { text($0.frame) + ($0.isActive ? " bent" : " flat") }.joined(separator: "; "))")
                    Text("Column: \(edge)")
                }
                .font(.footnote)
                .padding()
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("test.numbers")
            }
        }
    }

    private var edge: String {
        switch columnEdge {
        case .leading: "leading"
        case .trailing: "trailing"
        case nil: "none"
        }
    }

    private func text(_ area: CGRect) -> String {
        "\(Int(area.minX)), \(Int(area.minY)), \(Int(area.width)) x \(Int(area.height))"
    }
}
#endif
