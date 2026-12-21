import SwiftUI
import WinLabUI

/// Order: today's menu by category. A dish with options opens them; Order sends one line. The portal refuses an
/// order until the last bento is rated, so those dishes come first, with stars.
struct OrderSheet: View {
    @Environment(Portal.self) private var portal
    @Environment(\.dismiss) private var dismiss
    let order: BentoOrder
    let ordered: () async -> Void
    @State private var rated: Set<String> = []

    var body: some View {
        NavigationStack {
            List {
                let toRate = order.toRate.filter { !rated.contains($0.menuItemId) }
                if !toRate.isEmpty {
                    Section("先評分上次的便當") {
                        ForEach(toRate) { dish in
                            HStack {
                                Text(dish.name)
                                Spacer()
                                Stars { score in
                                    try? await portal.send("rate_bento_dish",
                                                           ["menuItemId": dish.menuItemId, "score": score])
                                    _ = withAnimation { rated.insert(dish.menuItemId) }
                                }
                            }
                        }
                    }
                }
                ForEach(categories, id: \.self) { category in
                    Section(category) {
                        ForEach(order.menu.filter { $0.category == category }) { dish in
                            NavigationLink(value: dish) {
                                HStack {
                                    Text(dish.name)
                                    Spacer()
                                    Text(price(dish.price)).monospacedDigit().foregroundStyle(.secondary)
                                }
                            }
                            .disabled(!toRate.isEmpty)
                        }
                    }
                }
            }
            .navigationTitle(order.restaurant.name ?? "點餐")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: BentoOrder.Dish.self) { dish in
                DishScreen(order: order, dish: dish) {
                    await ordered()
                    dismiss()
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("關閉", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }

    private var categories: [String] {
        var seen: [String] = []
        for dish in order.menu where !seen.contains(dish.category) { seen.append(dish.category) }
        return seen
    }
}

/// One dish: every option group (one pick, or several where the group allows), then Order.
struct DishScreen: View {
    @Environment(Portal.self) private var portal
    let order: BentoOrder
    let dish: BentoOrder.Dish
    let ordered: () async -> Void
    @State private var picked: [String: Set<String>] = [:]
    @State private var sending = false
    @State private var failed: String?

    var body: some View {
        List {
            ForEach(order.optionGroups) { group in
                Section(group.name) {
                    ForEach(group.values) { value in
                        Button {
                            toggle(group, value)
                        } label: {
                            HStack {
                                Text(value.label)
                                Spacer()
                                if value.priceDelta != 0 {
                                    Text("+\(Int(value.priceDelta))").monospacedDigit().foregroundStyle(.secondary)
                                }
                                Image(systemName: "checkmark")
                                    .opacity(picked[group.id, default: []].contains(value.id) ? 1 : 0)
                                    .foregroundStyle(Color.brand)
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }
        }
        .navigationTitle(dish.name)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button {
                send()
            } label: {
                Text(sending ? "送出中…" : "點餐 \(price(total))")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: Metrics.tap)
            }
            .buttonStyle(.glassProminent)
            .disabled(!complete || sending)
            .padding(.horizontal, Space.edge)
            .accessibilityIdentifier("place-order")
        }
        .alert(failed ?? "", isPresented: Binding(get: { failed != nil }, set: { _ in failed = nil })) {
            Button("好") {}
        }
    }

    /// Every required group has its pick.
    private var complete: Bool {
        order.optionGroups.allSatisfy { !$0.required || !(picked[$0.id] ?? []).isEmpty }
    }

    private var total: Double {
        dish.price + order.optionGroups.flatMap { group in
            group.values.filter { picked[group.id, default: []].contains($0.id) }.map(\.priceDelta)
        }.reduce(0, +)
    }

    private func toggle(_ group: BentoOrder.Group, _ value: BentoOrder.Group.Value) {
        var chosen = picked[group.id, default: []]
        if chosen.contains(value.id) {
            if !group.required || group.multiple { chosen.remove(value.id) }
        } else {
            if !group.multiple { chosen.removeAll() }
            chosen.insert(value.id)
        }
        picked[group.id] = chosen
    }

    private func send() {
        sending = true
        Task {
            do {
                // In the menu's order, as the portal lists a line's options.
                let options = order.optionGroups.flatMap { group in
                    group.values.map(\.id).filter { picked[group.id, default: []].contains($0) }
                }
                try await portal.send("add_bento_order_item", [
                    "orderId": order.order.id,
                    "items": [["menuItemId": dish.id, "optionValueIds": options, "quantity": 1]],
                ])
                await ordered()
            } catch { failed = error.localizedDescription }
            sending = false
        }
    }
}

/// Five stars; a tap gives that many.
struct Stars: View {
    let rate: (Int) async -> Void
    @State private var given = 0

    var body: some View {
        HStack(spacing: 0) {
            ForEach(1...5, id: \.self) { score in
                Button {
                    given = score
                    Task { await rate(score) }
                } label: {
                    Image(systemName: score <= given ? "star.fill" : "star")
                        .foregroundStyle(score <= given ? AnyShapeStyle(.yellow) : AnyShapeStyle(.secondary))
                        .frame(width: Metrics.tap, height: Metrics.tap)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(score) 顆星")
            }
        }
    }
}
