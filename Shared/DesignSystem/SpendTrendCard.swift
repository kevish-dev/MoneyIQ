import SwiftUI
import Charts
import MoneyIQCore

/// Spending trend with a monthly or yearly range and a scrubbable data point.
struct SpendTrendCard: View {
    enum Granularity: String, CaseIterable, Identifiable {
        case monthly = "Monthly"
        case yearly = "Yearly"
        var id: String { rawValue }
    }

    let monthlyTotals: [InsightsEngine.MonthlyTotal]
    let yearlyTotals: [InsightsEngine.YearlyTotal]
    let currencyCode: String
    /// The month currently browsed elsewhere on the Insights screen (via
    /// the month navigator) — drives which point is permanently highlighted
    /// and which header total/pill show, so this card stays in sync with
    /// the rest of the page instead of always just showing "the latest."
    let selectedMonth: Date
    let selectedMonthTotal: Decimal
    let selectedMonthPercentChange: Double?
    let selectedYearTotal: Decimal
    let selectedYearPercentChange: Double?
    /// Called when the user drags/taps a specific month's point while in
    /// Monthly mode, so the rest of the page (category breakdown, top
    /// merchants, ...) can jump to that month too.
    let onSelectMonth: (Date) -> Void

    @State private var granularity: Granularity = .monthly
    @State private var scrubIndex: Int?

    private var calendar: Calendar { .current }

    private struct Point: Identifiable {
        var id: Date { date }
        let date: Date
        let total: Decimal
    }

    private var points: [Point] {
        switch granularity {
        case .monthly: monthlyTotals.map { Point(date: $0.monthStart, total: $0.total) }
        case .yearly: yearlyTotals.map { Point(date: $0.yearStart, total: $0.total) }
        }
    }

    /// The index matching `selectedMonth` (or its year), if it falls within
    /// the currently displayed trailing window — nil when the user has
    /// navigated further back than the chart shows, in which case nothing
    /// is permanently highlighted until they scrub.
    private var settledIndex: Int? {
        points.firstIndex { point in
            granularity == .monthly
                ? calendar.isDate(point.date, equalTo: selectedMonth, toGranularity: .month)
                : calendar.isDate(point.date, equalTo: selectedMonth, toGranularity: .year)
        }
    }

    private var highlightedIndex: Int? { scrubIndex ?? settledIndex }

    private var headerTotal: Decimal {
        granularity == .monthly ? selectedMonthTotal : selectedYearTotal
    }

    private var headerPercentChange: Double? {
        granularity == .monthly ? selectedMonthPercentChange : selectedYearPercentChange
    }

    private var hasAnySpend: Bool { points.contains { $0.total != 0 } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            Text(headerTotal, format: .currency(code: currencyCode))
                .font(.largeTitle.weight(.semibold))
                .monospacedDigit()
                .contentTransition(.numericText())

            if !hasAnySpend {
                Text("No spending yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                chart
                    .frame(height: 160)
            }
        }
        .summaryGlass()
        .animation(.easeInOut(duration: 0.3), value: headerTotal)
        .animation(.spring(duration: 0.4, bounce: 0.25), value: granularity)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(granularity == .monthly ? "Monthly spending" : "Yearly spending")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Menu {
                    Picker("Range", selection: $granularity) {
                        ForEach(Granularity.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                } label: {
                    Label(granularity.rawValue, systemImage: "chevron.down")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.glass)
                .accessibilityLabel("Chart range")
                .accessibilityValue(granularity.rawValue)
            }

            if let headerPercentChange {
                Label(
                    headerPercentChange.formatted(.percent.precision(.fractionLength(1))) + " vs. previous \(granularity == .monthly ? "month" : "year")",
                    systemImage: headerPercentChange == 0 ? "minus" : headerPercentChange > 0 ? "arrow.up.right" : "arrow.down.right"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var chart: some View {
        let chartPoints = points

        return Chart(chartPoints) { point in
            AreaMark(
                x: .value("Period", point.date),
                y: .value("Spend", NSDecimalNumber(decimal: point.total).doubleValue)
            )
            .foregroundStyle(
                LinearGradient(colors: [Color.primary.opacity(0.16), Color.primary.opacity(0.02)], startPoint: .top, endPoint: .bottom)
            )
            .interpolationMethod(.catmullRom)

            LineMark(
                x: .value("Period", point.date),
                y: .value("Spend", NSDecimalNumber(decimal: point.total).doubleValue)
            )
            .foregroundStyle(.primary)
            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            .interpolationMethod(.catmullRom)

            if let highlightedIndex, chartPoints.indices.contains(highlightedIndex), chartPoints[highlightedIndex].id == point.id {
                PointMark(
                    x: .value("Period", point.date),
                    y: .value("Spend", NSDecimalNumber(decimal: point.total).doubleValue)
                )
                .foregroundStyle(.primary)
                .symbolSize(90)

                RuleMark(x: .value("Period", point.date))
                    .foregroundStyle(Color.primary.opacity(0.25))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic) { value in
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(granularity == .monthly ? date.formatted(.dateTime.month(.abbreviated)) : date.formatted(.dateTime.year()))
                            .font(.caption)
                            .foregroundStyle(Color.primary.opacity(0.72))
                    }
                }
            }
        }
        .chartYAxis(.hidden)
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle()
                    .fill(.clear)
                    .contentShape(Rectangle())
                    // Let vertical drags scroll the page without changing the month.
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if isChartSelection(value.translation) {
                                    updateSelection(at: value.location, proxy: proxy, geometry: geometry)
                                } else {
                                    scrubIndex = nil
                                }
                            }
                            .onEnded { value in
                                if isChartSelection(value.translation), granularity == .monthly,
                                   let scrubIndex, points.indices.contains(scrubIndex) {
                                    onSelectMonth(points[scrubIndex].date)
                                }
                                withAnimation(.easeOut(duration: 0.2)) { scrubIndex = nil }
                            }
                    )
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            updateSelection(at: location, proxy: proxy, geometry: geometry)
                        case .ended:
                            withAnimation(.easeOut(duration: 0.2)) { scrubIndex = nil }
                        }
                    }
            }
        }
        .overlay(alignment: .top) {
            Group {
                if let scrubIndex, points.indices.contains(scrubIndex) {
                    SpendTrendTooltip(
                        amount: points[scrubIndex].total,
                        currencyCode: currencyCode,
                        percentChange: percentChange(at: scrubIndex),
                        periodLabel: periodLabel(for: points[scrubIndex].date)
                    )
                    .transition(.scale(scale: 0.85, anchor: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.25, bounce: 0.3), value: scrubIndex)
        }
    }

    private func periodLabel(for date: Date) -> String {
        granularity == .monthly ? date.formatted(.dateTime.month(.wide).year()) : date.formatted(.dateTime.year())
    }

    private func isChartSelection(_ translation: CGSize) -> Bool {
        abs(translation.height) <= 8 || abs(translation.width) >= abs(translation.height)
    }

    private func percentChange(at index: Int) -> Double? {
        guard index > 0, points.indices.contains(index - 1) else { return nil }
        let previous = points[index - 1].total
        let current = points[index].total
        guard previous > 0 else { return nil }
        return NSDecimalNumber(decimal: (current - previous) / previous).doubleValue
    }

    private func updateSelection(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) {
        guard !points.isEmpty else { return }
        guard let plotFrame = proxy.plotFrame else { return }
        let origin = geometry[plotFrame].origin
        let xPosition = location.x - origin.x
        guard let date: Date = proxy.value(atX: xPosition) else { return }
        guard let closest = points.indices.min(by: {
            abs(points[$0].date.timeIntervalSince(date)) < abs(points[$1].date.timeIntervalSince(date))
        }) else { return }
        if scrubIndex != closest {
            scrubIndex = closest
        }
    }
}

/// Amount and period shown while scrubbing the trend line.
private struct SpendTrendTooltip: View {
    let amount: Decimal
    let currencyCode: String
    let percentChange: Double?
    let periodLabel: String

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(amount, format: .currency(code: currencyCode))
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.primary)
                    if let percentChange {
                        Label(
                            percentChange.formatted(.percent.precision(.fractionLength(1))),
                            systemImage: percentChange >= 0 ? "arrow.up.right" : "arrow.down.right"
                        )
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.primary.opacity(0.1), in: Capsule())
                        .foregroundStyle(.primary)
                    }
                }
                Text(periodLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.2), radius: 8, y: 4)

            TooltipTriangle()
                .fill(AppTheme.surface)
                .frame(width: 14, height: 8)
        }
    }
}

private struct TooltipTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}
