//
//  PlayerReorder.swift
//  Player
//
//  Rows that change places by dragging their handle. The page scrolls along at
//  its edges.
//

import SwiftUI
import UIKit

/// Lives in a scroll view whose place is given with `scroll`.
struct PlayerReorderStack<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @Binding var scroll: ScrollPosition
    /// From one place to another, counted in the list as it was and as it is then.
    let move: (_ from: Int, _ to: Int) -> Void
    @ViewBuilder let row: (Item, Int, PlayerReorderHandle) -> Row

    @State private var held: Held?
    /// The order while a row is held. The list itself changes when it is let go.
    @State private var order: [Item.ID] = []
    @State private var heights: [Item.ID: CGFloat] = [:]
    @State private var page = Page()
    @State private var edgeScroll: Task<Void, Never>?

    private struct Held {
        let id: Item.ID
        let from: Int
        /// Where in the content the finger would be if the row lay in its place.
        var start: CGFloat
        var offset: CGFloat = 0
        var isLanding = false
    }

    private struct Page: Equatable {
        var top: CGFloat = 0
        var height: CGFloat = 0
        var length: CGFloat = 0
    }

    private var shown: [Item] {
        guard held != nil else { return items }
        let known = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return order.compactMap { known[$0] }
    }

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                let isHeld = held?.id == item.id
                row(item, index, handle(item, index))
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[item.id] = $0 }
                    .background {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(.ultraThinMaterial)
                            .padding(.horizontal, 8)
                            .shadow(color: .black.opacity(0.3), radius: 14, y: 6)
                            .opacity(isHeld && held?.isLanding == false ? 1 : 0)
                    }
                    .scaleEffect(isHeld && held?.isLanding == false ? 1.02 : 1)
                    .offset(y: isHeld ? held?.offset ?? 0 : 0)
                    // The held row stays under the finger while the others make room.
                    .transaction { if isHeld, held?.isLanding == false { $0.animation = nil } }
                    .zIndex(isHeld ? 1 : 0)
                    .accessibilityAction(named: Text("Move up")) { if index > 0 { move(index, index - 1) } }
                    .accessibilityAction(named: Text("Move down")) { if index + 1 < items.count { move(index, index + 1) } }
            }
        }
        .onScrollGeometryChange(for: Page.self) { geometry in
            Page(top: geometry.contentOffset.y, height: geometry.containerSize.height, length: geometry.contentSize.height)
        } action: { _, new in page = new }
        .onDisappear { edgeScroll?.cancel() }
    }

    private func height(_ index: Int) -> CGFloat { order.indices.contains(index) ? heights[order[index]] ?? 64 : 64 }

    private func handle(_ item: Item, _ index: Int) -> PlayerReorderHandle {
        PlayerReorderHandle(isHeld: held?.id == item.id) { finger in
            if held == nil {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                order = items.map(\.id)
                held = Held(id: item.id, from: index, start: finger + page.top)
            }
            guard held?.id == item.id, held?.isLanding == false else { return }
            drag(to: finger)
            scrollAlong(finger)
        } ended: {
            if held?.id == item.id { drop() }
        }
    }

    /// `finger` is its place in the visible part of the page.
    private func drag(to finger: CGFloat) {
        guard var now = held, var place = order.firstIndex(of: now.id) else { return }
        now.offset = finger + page.top - now.start
        var next = order
        // It changes places with a neighbor when it covers half of it.
        while place + 1 < next.count, now.offset > height(place + 1) / 2 {
            let step = height(place + 1)
            next.swapAt(place, place + 1)
            (place, now.start, now.offset) = (place + 1, now.start + step, now.offset - step)
        }
        while place > 0, -now.offset > height(place - 1) / 2 {
            let step = height(place - 1)
            next.swapAt(place, place - 1)
            (place, now.start, now.offset) = (place - 1, now.start - step, now.offset + step)
        }
        held = now
        guard next != order else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) { order = next }
    }

    private func scrollAlong(_ finger: CGFloat) {
        edgeScroll?.cancel()
        let edge: CGFloat = 90
        let speed: CGFloat = finger < edge ? finger - edge : finger > page.height - edge ? finger - (page.height - edge) : 0
        guard speed != 0 else { return }
        edgeScroll = Task { @MainActor in
            while !Task.isCancelled, held != nil {
                try? await Task.sleep(for: .milliseconds(16))
                let next = min(max(0, page.length - page.height), max(0, page.top + speed * 0.14))
                guard !Task.isCancelled, abs(next - page.top) > 0.5 else { return }
                scroll.scrollTo(y: next)
                page.top = next
                drag(to: finger)
            }
        }
    }

    private func drop() {
        edgeScroll?.cancel()
        guard let now = held, !now.isLanding, let to = order.firstIndex(of: now.id) else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.9)) {
            held?.isLanding = true
            held?.offset = 0
        } completion: {
            held = nil
            if to != now.from { move(now.from, to) }
        }
    }
}

/// The three lines at the end of a row.
struct PlayerReorderHandle: View {
    let isHeld: Bool
    let dragged: (CGFloat) -> Void
    let ended: () -> Void
    @GestureState private var isDown = false

    var body: some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(isHeld ? .primary : .tertiary)
            .frame(width: 44, height: 48)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .scrollView(axis: .vertical))
                    .updating($isDown) { _, down, _ in down = true }
                    .onChanged { dragged($0.location.y) }
            )
            // Let go, or taken away by the system.
            .onChange(of: isDown) { _, down in if !down { ended() } }
            .accessibilityHidden(true)
    }
}
