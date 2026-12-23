#if DEBUG
import SwiftUI

/// Not a part of the app: its layout in gray boxes, opened with "-testBoxes". It answers, before screens are built on it: does the
/// column of the iPhone Duo take the buttons of one stack that shows two pages, on Collection, or does it need iOS's own split view, as
/// on Games? How wide is it? Do taps reach the picture beside Add? What does a page look like that is pushed over both?
struct Boxes: View {
    @State private var window = Window(size: .zero)
    @State private var tab = "Now"
    @State private var path: [Int] = []
    @State private var chosen: Int?
    @State private var taps = 0
    @State private var word = ""
    @Environment(\.dynamicTypeSize) private var letters

    private var pages: Pages { Pages.at(window, isLargeText: letters.isAccessibilitySize) }

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { now }
                .tabItem { Label("Now", systemImage: "photo.artframe") }.tag("Now")
            NavigationStack(path: $path) {
                TwoPages(pages) { grid } other: { other }
                    .bars([add])
                    .searchable(text: $word)
                    .smallSearch()
                    .navigationBarTitleDisplayMode(.inline)
                    .navigationDestination(for: Int.self) { deeper($0) }
            }
            .tabItem { Label("Collection", systemImage: "square.grid.2x2") }.tag("Collection")
            split
                .tabItem { Label("Games", systemImage: "gamecontroller") }.tag("Games")
            NavigationStack {
                TwoPages(pages) { form } other: { wall }.navigationBarTitleDisplayMode(.inline)
            }
            .tabItem { Label("Frame", systemImage: "slider.horizontal.3") }.tag("Frame")
        }
        .background {
            Color.clear
                .onGeometryChange(for: Window.self) { Window(size: $0.size, folds: $0.folds).rounded } action: { new in
                    if new != window { window = new }
                }
                .ignoresSafeArea()
        }
    }

    private var add: BarItem { BarItem(title: "Add", symbol: "plus", place: .pinned, isImportant: true) {} }

    // MARK: Now

    /// Up to the upper edge, under the bar.
    private var now: some View {
        HStack(spacing: 24) {
            Button { taps += 1 } label: { box("Taps: \(taps)").aspectRatio(9 / 16, contentMode: .fit) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("boxes.picture")
            Numbers(name: "Now", window: window, pages: pages).frame(maxWidth: 300)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(edges: .top)
        .bars([add])
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Two pages in one stack

    private var grid: some View {
        ScrollView {
            Text("Collection").font(.largeTitle).frame(maxWidth: .infinity, alignment: .leading)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 12)], spacing: 12) {
                ForEach(0..<40, id: \.self) { at in
                    Button {
                        if pages.areTwo { chosen = at } else { path.append(at) }
                    } label: {
                        box("\(at)").aspectRatio(9 / 16, contentMode: .fit)
                            .overlay { if pages.areTwo, chosen == at { Rectangle().stroke(.pink, lineWidth: 3) } }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("boxes.tile.\(at)")
                }
            }
        }
        .padding(.horizontal, 16)
        .overlay(alignment: .bottomLeading) { Numbers(name: "List", window: window, pages: pages) }
    }

    /// What was chosen, else the wall. With a piece the bar gets one button more, which comes from this page and not from the list.
    @ViewBuilder private var other: some View {
        if let chosen {
            VStack {
                box("Piece \(chosen)").aspectRatio(9 / 16, contentMode: .fit)
                Button("Deeper") { path.append(100 + chosen) }.accessibilityIdentifier("boxes.deeper")
                Button("The wall again") { self.chosen = nil }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Share", systemImage: "square.and.arrow.up") {} } }
        } else {
            wall
        }
    }

    private var wall: some View {
        VStack {
            box("The wall").aspectRatio(9 / 16, contentMode: .fit)
            Numbers(name: "Wall", window: window, pages: pages)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func deeper(_ at: Int) -> some View {
        VStack {
            box("Page \(at)")
            Numbers(name: "Pushed", window: window, pages: pages)
        }
        .padding()
        .bars([BarItem(title: "Share", symbol: "square.and.arrow.up", place: .pinned) {}])
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: The same with iOS's split view

    private var split: some View {
        NavigationSplitView {
            List(0..<40, id: \.self) { Text("Row \($0)") }.navigationTitle("Games").bars([add])
        } detail: {
            NavigationStack { wall.bars([BarItem(title: "Share", symbol: "square.and.arrow.up", place: .pinned) {}]) }
        }
        .navigationSplitViewStyle(.balanced)
    }

    private var form: some View {
        Form {
            Toggle("Screen", isOn: .constant(true))
            Toggle("Automatic brightness", isOn: .constant(false))
        }
    }

    private func box(_ text: String) -> some View {
        ZStack {
            Rectangle().fill(.gray.opacity(0.35))
            Rectangle().strokeBorder(.gray)
            Text(text).font(.footnote)
        }
        .contentShape(Rectangle())
    }
}

/// What a picture alone does not tell. "Free" is the part of the page that iOS's bars leave.
private struct Numbers: View {
    let name: String
    let window: Window
    let pages: Pages
    @Environment(\.columnEdge) private var columnEdge
    @State private var here = ""

    var body: some View {
        VStack(alignment: .leading) {
            Text(name).font(.headline)
            Text("Window \(Int(window.size.width)) x \(Int(window.size.height))")
            Text(here)
            Text("Folds: \(window.folds.map { "\(text($0.frame)) \($0.isActive ? "bent" : "flat")" }.joined(separator: "; "))")
            Text("Pages: \(String(describing: pages))")
            Text("Column: \(columnEdge.map { $0 == .leading ? "leading" : "trailing" } ?? "none")")
        }
        .font(.caption2)
        // Always as large, whatever it says: it tells its own place, and must not move by telling it.
        .frame(width: 230, height: 110, alignment: .topLeading)
        .clipped()
        .background(.background.opacity(0.85))
        .onGeometryChange(for: String.self) { proxy in
            let bars = proxy.safeAreaInsets, place = proxy.frame(in: .global)
            return "At \(Int(place.minX)), \(Int(place.minY)); bars \(Int(bars.leading)) \(Int(bars.top)) \(Int(bars.trailing)) \(Int(bars.bottom))"
        } action: { new in
            if new != here { here = new }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("boxes.numbers.\(name)")
    }

    private func text(_ area: CGRect) -> String {
        "\(Int(area.minX)), \(Int(area.minY)), \(Int(area.width)) x \(Int(area.height))"
    }
}

extension View {
    /// "-testWindow 400x834" puts the whole app into a box of this size, on a large iPad: no program can drag a window there. The box has
    /// neither the bars nor the folds of the device whose size it takes.
    @ViewBuilder
    func inTestWindow() -> some View {
        if let size = TestArguments().window {
            environment(\.horizontalSizeClass, size.width < 600 ? .compact : .regular)
                .frame(width: size.width, height: size.height)
                .clipped()
                .border(.pink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
        } else {
            self
        }
    }
}
#endif
