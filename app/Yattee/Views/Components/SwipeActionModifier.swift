//
//  SwipeActionModifier.swift
//  Yattee
//
//  ViewModifier implementing swipe-to-reveal action buttons. A swipe that goes
//  far does what the first of them does, without a tap.
//

import SwiftUI

extension View {
    /// Adds swipe actions to a view (trailing swipe to reveal action buttons).
    @ViewBuilder
    func swipeActions(
        config: SwipeActionConfig = .init(),
        @SwipeActionBuilder actions: () -> [SwipeAction]
    ) -> some View {
        modifier(SwipeActionModifier(config: config, actions: actions()))
    }

    /// Adds swipe actions to a view using an array directly.
    /// Use this variant when building actions dynamically.
    @ViewBuilder
    func swipeActions(
        config: SwipeActionConfig = .init(),
        actionsArray: [SwipeAction]
    ) -> some View {
        modifier(SwipeActionModifier(config: config, actions: actionsArray))
    }
}

/// Shared state ensuring only one row can be swiped open at a time.
@MainActor
@Observable
final class SwipeActionSharedState {
    static let shared = SwipeActionSharedState()

    /// The ID of the currently active (swiped open) row, if any.
    var activeSwipeAction: String?

    private init() {}
}

/// ViewModifier that implements the swipe behavior with action buttons.
struct SwipeActionModifier: ViewModifier {
    var config: SwipeActionConfig
    var actions: [SwipeAction]

    // View state
    @State private var resetPositionTrigger = false
    @State private var offsetX: CGFloat = 0
    @State private var lastStoredOffsetX: CGFloat = 0
    @State private var bounceOffset: CGFloat = 0
    @State private var progress: CGFloat = 0
    /// The row was pulled so far that letting go does the first action.
    @State private var isPulledFar = false
    @State private var width: CGFloat = 0

    // Scroll tracking for auto-close on scroll
    @State private var storedScrollOffset: CGFloat?

    // Shared state reference (computed to avoid inclusion in memberwise init)
    private var sharedState: SwipeActionSharedState { SwipeActionSharedState.shared }
    @State private var currentID = UUID().uuidString

    func body(content: Content) -> some View {
        swipeableContent(content)
            .gesture(
                SwipeGesture(
                    onBegan: { gestureDidBegan() },
                    onChange: { value in gestureDidChange(translation: value.translation) },
                    onEnded: { value in gestureDidEnded(translation: value.translation, velocity: value.velocity) }
                )
            )
            .onChange(of: resetPositionTrigger) { _, _ in
                reset()
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onGeometryChange(for: CGFloat.self) {
                $0.frame(in: .scrollView).minY
            } action: { newValue in
                if let storedScrollOffset, storedScrollOffset != newValue {
                    reset()
                }
            }
            .onChange(of: sharedState.activeSwipeAction) { _, newValue in
                if newValue != currentID && offsetX != 0 {
                    reset()
                }
            }
    }

    /// The content view with swipe overlay and offset applied.
    @ViewBuilder
    private func swipeableContent(_ content: Content) -> some View {
        content
            .overlay {
                Rectangle()
                    .foregroundStyle(.clear)
                    .containerRelativeFrame(config.occupiesFullWidth ? .horizontal : .init())
                    .overlay(alignment: .trailing) {
                        // Only once the row is swiped: a long list is lighter
                        // without them, and VoiceOver doesn't find them early.
                        if progress != 0 { actionsView }
                    }
            }
            .compositingGroup()
            .offset(x: offsetX)
            .offset(x: bounceOffset)
            .mask {
                Rectangle()
                    .containerRelativeFrame(config.occupiesFullWidth ? .horizontal : .init())
            }
    }

    /// The action buttons that slide in from the trailing edge.
    @ViewBuilder
    private var actionsView: some View {
        ZStack {
            ForEach(actions.indices, id: \.self) { index in
                let action = actions[index]
                // Pulled far, the first one takes the place of all of them.
                let isFirst = index == 0, own = isFirst && isPulledFar ? max(action.size.width, -offsetX - config.trailingPadding * 2) : action.size.width

                GeometryReader { proxy in
                    let size = proxy.size
                    let spacing = config.spacing * CGFloat(index)
                    let offset = (CGFloat(index) * size.width) + spacing

                    Button {
                        action.action { [self] in
                            resetPositionTrigger.toggle()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(icon: action.symbolImage).font(action.font)
                            if isFirst, isPulledFar {
                                Text(verbatim: action.spokenName).font(.subheadline.weight(.semibold)).lineLimit(1).fixedSize().transition(.opacity)
                            }
                        }
                        .foregroundStyle(action.tint)
                        .frame(width: own, height: size.height)
                        .background(action.background, in: Capsule())
                    }
                    .accessibilityLabel(Text(verbatim: action.spokenName))
                    .offset(x: offset * progress)
                    .opacity(isFirst || !isPulledFar ? 1 : 0)
                }
                .frame(width: action.size.width, height: action.size.height, alignment: .leading)
            }
        }
        .visualEffect { content, proxy in
            content.offset(x: proxy.size.width)
        }
        .offset(x: config.leadingPadding)
    }

    // MARK: - Gesture Handlers

    private func gestureDidBegan() {
        storedScrollOffset = lastStoredOffsetX
        sharedState.activeSwipeAction = currentID
    }

    private func gestureDidChange(translation: CGSize) {
        // The buttons first, and then the row goes on with the finger
        let pull = max(0, -(translation.width + lastStoredOffsetX))
        offsetX = -(pull <= maxOffsetWidth ? pull : maxOffsetWidth + (pull - maxOffsetWidth) * 0.75)
        progress = min(1, pull / maxOffsetWidth)
        let isFar = !actions.isEmpty && pull > farPull
        guard isFar != isPulledFar else { return }
        UIImpactFeedbackGenerator(style: isFar ? .medium : .light).impactOccurred()
        withAnimation(.snappy(duration: 0.22)) { isPulledFar = isFar }
    }

    private func gestureDidEnded(translation: CGSize, velocity: CGSize) {
        if isPulledFar, let first = actions.first {
            first.action { reset() }
            // An action that opens something else may not say when it is done.
            reset()
            return
        }
        let endTarget = velocity.width + offsetX

        withAnimation(.snappy(duration: 0.3, extraBounce: 0)) {
            if -endTarget > (maxOffsetWidth * 0.6) {
                // Snap open
                offsetX = -maxOffsetWidth
                bounceOffset = 0
                progress = 1
            } else {
                // Reset to closed
                reset()
            }
        }

        lastStoredOffsetX = offsetX
    }

    private func reset() {
        withAnimation(.snappy(duration: 0.3, extraBounce: 0)) {
            offsetX = 0
            lastStoredOffsetX = 0
            progress = 0
            bounceOffset = 0
            isPulledFar = false
        }

        storedScrollOffset = nil
    }

    /// How far a row has to be pulled for its first action.
    private var farPull: CGFloat { max(maxOffsetWidth + 60, width * 0.5) }

    /// Maximum offset width based on action sizes and spacing.
    private var maxOffsetWidth: CGFloat {
        let totalActionSize = actions.reduce(CGFloat.zero) { result, action in
            result + action.size.width
        }

        let spacing = config.spacing * CGFloat(actions.count - 1)
        return totalActionSize + spacing + config.leadingPadding + config.trailingPadding
    }
}
