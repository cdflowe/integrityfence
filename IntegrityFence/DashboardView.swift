import SwiftUI

struct DashboardView: View {
    @State private var bidsStore = BidsStore.shared
    @State private var receiptStore = ReceiptStore.shared
    @State private var profitPeriod: ProfitPeriod = .monthly

    enum ProfitPeriod: String, CaseIterable {
        case weekly = "Weekly"
        case monthly = "Monthly"
        case yearly = "Yearly"
    }

    private var allBids: [SavedBid] { bidsStore.bids }
    private var bids: [SavedBid] { allBids.filter { $0.status == .accepted || $0.status == .completed } }
    private var completedBids: [SavedBid] { allBids.filter { $0.status == .completed } }

    private var totalRevenue: Double {
        bids.reduce(0) { $0 + $1.grandTotal }
    }

    private var totalExpenses: Double {
        bids.reduce(0) { $0 + receiptStore.totalSpent(for: $1.id) }
    }

    private var totalProfit: Double {
        totalRevenue - totalExpenses
    }

    private var averageBid: Double {
        bids.isEmpty ? 0 : totalRevenue / Double(bids.count)
    }

    private var thisMonthBids: [SavedBid] {
        let cal = Calendar.current
        let now = Date()
        return bids.filter { cal.isDate($0.date, equalTo: now, toGranularity: .month) }
    }

    private var thisMonthRevenue: Double {
        thisMonthBids.reduce(0) { $0 + $1.grandTotal }
    }

    private var outBidsCount: Int {
        allBids.filter { $0.status == .out }.count
    }

    private var categoryBreakdown: [(category: String, count: Int, total: Double)] {
        let grouped = Dictionary(grouping: bids, by: \.category)
        return grouped.map { (category: $0.key, count: $0.value.count, total: $0.value.reduce(0) { $0 + $1.grandTotal }) }
            .sorted { $0.total > $1.total }
    }

    private var monthlyTotals: [(month: String, total: Double)] {
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM yyyy"
        let grouped = Dictionary(grouping: bids) { fmt.string(from: $0.date) }
        let sorted = grouped.map { (month: $0.key, total: $0.value.reduce(0) { $0 + $1.grandTotal }) }
        return sorted.sorted { a, b in
            let dateA = fmt.date(from: a.month) ?? Date.distantPast
            let dateB = fmt.date(from: b.month) ?? Date.distantPast
            return dateA > dateB
        }
        .prefix(6)
        .reversed()
        .map { $0 }
    }

    private var maxMonthlyTotal: Double {
        monthlyTotals.map(\.total).max() ?? 1
    }

    // MARK: - Profit Breakdown Data

    private var profitBreakdown: [(label: String, revenue: Double, expenses: Double, profit: Double, bidCount: Int)] {
        let cal = Calendar.current
        let now = Date()

        switch profitPeriod {
        case .weekly:
            return weeklyBreakdown(cal: cal, now: now)
        case .monthly:
            return monthlyBreakdown(cal: cal, now: now)
        case .yearly:
            return yearlyBreakdown(cal: cal, now: now)
        }
    }

    private func weeklyBreakdown(cal: Calendar, now: Date) -> [(label: String, revenue: Double, expenses: Double, profit: Double, bidCount: Int)] {
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM d"
        var results: [(label: String, revenue: Double, expenses: Double, profit: Double, bidCount: Int)] = []

        for weekOffset in (0..<8).reversed() {
            guard let weekStart = cal.date(byAdding: .weekOfYear, value: -weekOffset, to: now) else { continue }
            let startOfWeek = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: weekStart)
            guard let start = cal.date(from: startOfWeek),
                  let end = cal.date(byAdding: .weekOfYear, value: 1, to: start) else { continue }

            let weekBids = bids.filter { $0.date >= start && $0.date < end }
            guard !weekBids.isEmpty else { continue }

            let revenue = weekBids.reduce(0) { $0 + $1.grandTotal }
            let expenses = weekBids.reduce(0) { $0 + receiptStore.totalSpent(for: $1.id) }
            let label = fmt.string(from: start)
            results.append((label: label, revenue: revenue, expenses: expenses, profit: revenue - expenses, bidCount: weekBids.count))
        }
        return results
    }

    private func monthlyBreakdown(cal: Calendar, now: Date) -> [(label: String, revenue: Double, expenses: Double, profit: Double, bidCount: Int)] {
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM yyyy"
        var results: [(label: String, revenue: Double, expenses: Double, profit: Double, bidCount: Int)] = []

        for monthOffset in (0..<12).reversed() {
            guard let monthDate = cal.date(byAdding: .month, value: -monthOffset, to: now) else { continue }
            let comps = cal.dateComponents([.year, .month], from: monthDate)

            let monthBids = bids.filter {
                let bc = cal.dateComponents([.year, .month], from: $0.date)
                return bc.year == comps.year && bc.month == comps.month
            }
            guard !monthBids.isEmpty else { continue }

            let revenue = monthBids.reduce(0) { $0 + $1.grandTotal }
            let expenses = monthBids.reduce(0) { $0 + receiptStore.totalSpent(for: $1.id) }
            let label = fmt.string(from: monthDate)
            results.append((label: label, revenue: revenue, expenses: expenses, profit: revenue - expenses, bidCount: monthBids.count))
        }
        return results
    }

    private func yearlyBreakdown(cal: Calendar, now: Date) -> [(label: String, revenue: Double, expenses: Double, profit: Double, bidCount: Int)] {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy"
        var results: [(label: String, revenue: Double, expenses: Double, profit: Double, bidCount: Int)] = []

        let years = Set(bids.map { cal.component(.year, from: $0.date) }).sorted()
        for year in years {
            let yearBids = bids.filter { cal.component(.year, from: $0.date) == year }
            let revenue = yearBids.reduce(0) { $0 + $1.grandTotal }
            let expenses = yearBids.reduce(0) { $0 + receiptStore.totalSpent(for: $1.id) }
            results.append((label: "\(year)", revenue: revenue, expenses: expenses, profit: revenue - expenses, bidCount: yearBids.count))
        }
        return results
    }

    private var maxProfitRevenue: Double {
        profitBreakdown.map(\.revenue).max() ?? 1
    }

    // MARK: - Win/Loss Data

    private var wonBids: [SavedBid] {
        allBids.filter { $0.status == .accepted || $0.status == .completed }
    }

    private var lostBids: [SavedBid] {
        allBids.filter { $0.status == .lost }
    }

    private var sentBids: [SavedBid] {
        allBids.filter { $0.status != .working }
    }

    private var winRate: Double {
        sentBids.isEmpty ? 0 : Double(wonBids.count) / Double(sentBids.count) * 100
    }

    private var wonRevenue: Double {
        wonBids.reduce(0) { $0 + $1.grandTotal }
    }

    private var lostRevenue: Double {
        lostBids.reduce(0) { $0 + $1.grandTotal }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack(spacing: 12) {
                    StatCard(title: "Completed", value: "\(completedBids.count)", icon: "flag.checkered", color: .purple)
                    StatCard(title: "Revenue", value: formatCurrency(totalRevenue), icon: "dollarsign.circle.fill", color: .green)
                }
                .padding(.horizontal)

                HStack(spacing: 12) {
                    StatCard(title: "Accepted", value: "\(allBids.filter { $0.status == .accepted }.count)", icon: "checkmark.seal.fill", color: .green)
                    StatCard(title: "Out", value: "\(outBidsCount)", icon: "clock.arrow.circlepath", color: Theme.orange)
                }
                .padding(.horizontal)

                HStack(spacing: 12) {
                    StatCard(title: "This Month", value: formatCurrency(thisMonthRevenue), icon: "calendar", color: .blue)
                    StatCard(title: "Avg Bid", value: formatCurrency(averageBid), icon: "chart.bar.fill", color: .teal)
                }
                .padding(.horizontal)

                // MARK: - Win/Loss Rate
                if !sentBids.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Win / Loss Rate")
                            .font(.headline)
                            .padding(.horizontal)

                        // Win rate gauge
                        VStack(spacing: 8) {
                            ZStack {
                                Circle()
                                    .stroke(Color.red.opacity(0.2), lineWidth: 12)
                                Circle()
                                    .trim(from: 0, to: winRate / 100)
                                    .stroke(Color.green, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                                VStack(spacing: 2) {
                                    Text(String(format: "%.0f%%", winRate))
                                        .font(.title)
                                        .fontWeight(.bold)
                                        .foregroundStyle(winRate >= 50 ? .green : .red)
                                    Text("Win Rate")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(width: 100, height: 100)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)

                        // Stats row
                        HStack(spacing: 0) {
                            VStack(spacing: 4) {
                                Text("\(wonBids.count)")
                                    .font(.title3)
                                    .fontWeight(.bold)
                                    .foregroundStyle(.green)
                                Text("Won")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(formatCurrency(wonRevenue))
                                    .font(.caption2)
                                    .fontWeight(.medium)
                                    .foregroundStyle(.green)
                            }
                            .frame(maxWidth: .infinity)

                            VStack(spacing: 4) {
                                Text("\(lostBids.count)")
                                    .font(.title3)
                                    .fontWeight(.bold)
                                    .foregroundStyle(.red)
                                Text("Lost")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(formatCurrency(lostRevenue))
                                    .font(.caption2)
                                    .fontWeight(.medium)
                                    .foregroundStyle(.red)
                            }
                            .frame(maxWidth: .infinity)

                            VStack(spacing: 4) {
                                Text("\(outBidsCount)")
                                    .font(.title3)
                                    .fontWeight(.bold)
                                    .foregroundStyle(Theme.orange)
                                Text("Pending")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(formatCurrency(allBids.filter { $0.status == .out }.reduce(0) { $0 + $1.grandTotal }))
                                    .font(.caption2)
                                    .fontWeight(.medium)
                                    .foregroundStyle(Theme.orange)
                            }
                            .frame(maxWidth: .infinity)

                            VStack(spacing: 4) {
                                Text("\(sentBids.count)")
                                    .font(.title3)
                                    .fontWeight(.bold)
                                    .foregroundStyle(.primary)
                                Text("Total Sent")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(formatCurrency(sentBids.reduce(0) { $0 + $1.grandTotal }))
                                    .font(.caption2)
                                    .fontWeight(.medium)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .padding(.horizontal)
                    }
                    .padding(.vertical, 12)
                    .background(Theme.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal)
                }

                // MARK: - Profit Breakdown
                if !bids.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Profit Breakdown")
                                .font(.headline)
                            Spacer()
                        }
                        .padding(.horizontal)

                        // Period picker
                        Picker("Period", selection: $profitPeriod) {
                            ForEach(ProfitPeriod.allCases, id: \.self) { period in
                                Text(period.rawValue).tag(period)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal)

                        // Summary row
                        let breakdown = profitBreakdown
                        let periodRevenue = breakdown.reduce(0) { $0 + $1.revenue }
                        let periodExpenses = breakdown.reduce(0) { $0 + $1.expenses }
                        let periodProfit = periodRevenue - periodExpenses

                        HStack(spacing: 16) {
                            VStack(spacing: 2) {
                                Text("Revenue")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(formatCurrency(periodRevenue))
                                    .font(.caption)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.green)
                            }
                            VStack(spacing: 2) {
                                Text("Expenses")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(formatCurrency(periodExpenses))
                                    .font(.caption)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.red)
                            }
                            VStack(spacing: 2) {
                                Text("Profit")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(formatCurrency(periodProfit))
                                    .font(.caption)
                                    .fontWeight(.bold)
                                    .foregroundStyle(periodProfit >= 0 ? Theme.orange : .red)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Theme.background.opacity(0.5))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .padding(.horizontal)

                        // Breakdown rows
                        if breakdown.isEmpty {
                            Text("No data for this period")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        } else {
                            VStack(spacing: 6) {
                                ForEach(breakdown, id: \.label) { item in
                                    VStack(spacing: 4) {
                                        HStack {
                                            Text(item.label)
                                                .font(.caption)
                                                .fontWeight(.medium)
                                                .frame(width: profitPeriod == .yearly ? 40 : 65, alignment: .leading)

                                            GeometryReader { geo in
                                                ZStack(alignment: .leading) {
                                                    // Revenue bar
                                                    RoundedRectangle(cornerRadius: 3)
                                                        .fill(Color.green.opacity(0.3))
                                                        .frame(width: max(geo.size.width * (item.revenue / maxProfitRevenue), 4))

                                                    // Profit bar overlay
                                                    if item.profit > 0 {
                                                        RoundedRectangle(cornerRadius: 3)
                                                            .fill(Theme.orange.gradient)
                                                            .frame(width: max(geo.size.width * (item.profit / maxProfitRevenue), 2))
                                                    }
                                                }
                                            }
                                            .frame(height: 20)

                                            Text(formatCurrency(item.profit))
                                                .font(.caption2)
                                                .fontWeight(.semibold)
                                                .foregroundStyle(item.profit >= 0 ? Theme.orange : .red)
                                                .frame(width: 65, alignment: .trailing)
                                        }

                                        HStack {
                                            Spacer()
                                                .frame(width: profitPeriod == .yearly ? 40 : 65)
                                            HStack(spacing: 8) {
                                                Text("\(item.bidCount) bid\(item.bidCount == 1 ? "" : "s")")
                                                    .font(.system(size: 9))
                                                    .foregroundStyle(.tertiary)
                                                Text("R: \(formatCompact(item.revenue))")
                                                    .font(.system(size: 9))
                                                    .foregroundStyle(.green)
                                                if item.expenses > 0 {
                                                    Text("E: \(formatCompact(item.expenses))")
                                                        .font(.system(size: 9))
                                                        .foregroundStyle(.red)
                                                }
                                            }
                                            Spacer()
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal)
                        }
                    }
                    .padding(.vertical, 12)
                    .background(Theme.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal)
                }

                // MARK: - Monthly Revenue Chart
                if !monthlyTotals.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Monthly Revenue")
                            .font(.headline)
                            .padding(.horizontal)

                        VStack(spacing: 8) {
                            ForEach(monthlyTotals, id: \.month) { item in
                                HStack(spacing: 8) {
                                    Text(item.month)
                                        .font(.caption)
                                        .frame(width: 60, alignment: .trailing)
                                        .foregroundStyle(.secondary)

                                    GeometryReader { geo in
                                        RoundedRectangle(cornerRadius: 4)
                                            .fill(Theme.orange.gradient)
                                            .frame(width: max(geo.size.width * (item.total / maxMonthlyTotal), 4))
                                    }
                                    .frame(height: 24)

                                    Text(formatCurrency(item.total))
                                        .font(.caption)
                                        .fontWeight(.medium)
                                        .frame(width: 70, alignment: .trailing)
                                }
                            }
                        }
                        .padding(.horizontal)
                    }
                    .padding(.vertical, 12)
                    .background(Theme.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal)
                }

                if !categoryBreakdown.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("By Fence Type")
                            .font(.headline)
                            .padding(.horizontal)

                        ForEach(categoryBreakdown, id: \.category) { item in
                            HStack {
                                Image(systemName: item.category.contains("Chain Link") ? "link" : "rectangle.split.3x3")
                                    .font(.caption)
                                    .foregroundStyle(Theme.orange)
                                    .frame(width: 20)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.category)
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                    Text("\(item.count) bid\(item.count == 1 ? "" : "s")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(formatCurrency(item.total))
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(Theme.orange)
                            }
                            .padding(.horizontal)
                        }
                    }
                    .padding(.vertical, 12)
                    .background(Theme.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal)
                }

                // MARK: - Completed Bids Breakdown
                if !completedBids.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Completed Jobs")
                            .font(.headline)
                            .padding(.horizontal)

                        let target = AppSettings.shared.baseProfitMargin

                        ForEach(completedBids.sorted(by: { $0.date > $1.date })) { bid in
                            let spent = receiptStore.totalSpent(for: bid.id)
                            let profit = bid.grandTotal - spent
                            let profitPct = bid.grandTotal > 0 ? (profit / bid.grandTotal) * 100 : 0
                            let hitTarget = profitPct >= target

                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(bid.customerName.isEmpty ? "Unnamed Job" : bid.customerName)
                                        .font(.subheadline)
                                        .fontWeight(.semibold)
                                        .lineLimit(1)
                                    Spacer()
                                    if let accepted = bid.acceptedDate, let completed = bid.completedDate {
                                        let days = Calendar.current.dateComponents([.day], from: accepted, to: completed).day ?? 0
                                        HStack(spacing: 3) {
                                            Image(systemName: "clock")
                                                .font(.system(size: 9))
                                            Text("\(days)d")
                                                .font(.caption2)
                                                .fontWeight(.semibold)
                                        }
                                        .foregroundStyle(.blue)
                                    }
                                    Text(bid.date.formatted(date: .abbreviated, time: .omitted))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }

                                HStack(spacing: 0) {
                                    VStack(spacing: 2) {
                                        Text("Bid Total")
                                            .font(.system(size: 9))
                                            .foregroundStyle(.secondary)
                                        Text(formatCurrency(bid.grandTotal))
                                            .font(.caption)
                                            .fontWeight(.semibold)
                                    }
                                    .frame(maxWidth: .infinity)

                                    VStack(spacing: 2) {
                                        Text("Spent")
                                            .font(.system(size: 9))
                                            .foregroundStyle(.secondary)
                                        Text(formatCurrency(spent))
                                            .font(.caption)
                                            .fontWeight(.semibold)
                                            .foregroundStyle(.red)
                                    }
                                    .frame(maxWidth: .infinity)

                                    VStack(spacing: 2) {
                                        Text("Profit")
                                            .font(.system(size: 9))
                                            .foregroundStyle(.secondary)
                                        Text(formatCurrency(profit))
                                            .font(.caption)
                                            .fontWeight(.semibold)
                                            .foregroundStyle(profit >= 0 ? .green : .red)
                                    }
                                    .frame(maxWidth: .infinity)

                                    VStack(spacing: 2) {
                                        Text("Margin")
                                            .font(.system(size: 9))
                                            .foregroundStyle(.secondary)
                                        Text(String(format: "%.1f%%", profitPct))
                                            .font(.caption)
                                            .fontWeight(.semibold)
                                            .foregroundStyle(hitTarget ? .green : .red)
                                    }
                                    .frame(maxWidth: .infinity)

                                    VStack(spacing: 2) {
                                        Text("Target")
                                            .font(.system(size: 9))
                                            .foregroundStyle(.secondary)
                                        Image(systemName: hitTarget ? "checkmark.circle.fill" : "xmark.circle.fill")
                                            .font(.caption)
                                            .foregroundStyle(hitTarget ? .green : .red)
                                    }
                                    .frame(width: 40)
                                }

                                // Profit bar
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(Color.gray.opacity(0.15))
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(hitTarget ? Color.green.gradient : Color.red.gradient)
                                            .frame(width: max(geo.size.width * min(max(profitPct, 0), 100) / 100, 2))
                                        // Target marker
                                        Rectangle()
                                            .fill(Theme.orange)
                                            .frame(width: 2)
                                            .offset(x: geo.size.width * target / 100)
                                    }
                                }
                                .frame(height: 6)
                            }
                            .padding(10)
                            .background(Theme.background.opacity(0.5))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .padding(.horizontal)
                        }

                        // Summary footer
                        let totalBidAmount = completedBids.reduce(0) { $0 + $1.grandTotal }
                        let totalSpentAll = completedBids.reduce(0) { $0 + receiptStore.totalSpent(for: $1.id) }
                        let totalProfitAll = totalBidAmount - totalSpentAll
                        let avgMargin = totalBidAmount > 0 ? (totalProfitAll / totalBidAmount) * 100 : 0
                        let hitsCount = completedBids.filter { bid in
                            let s = receiptStore.totalSpent(for: bid.id)
                            let p = bid.grandTotal > 0 ? ((bid.grandTotal - s) / bid.grandTotal) * 100 : 0
                            return p >= target
                        }.count

                        HStack(spacing: 12) {
                            VStack(spacing: 2) {
                                Text("Avg Margin")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(String(format: "%.1f%%", avgMargin))
                                    .font(.caption)
                                    .fontWeight(.bold)
                                    .foregroundStyle(avgMargin >= target ? .green : .red)
                            }
                            VStack(spacing: 2) {
                                Text("Hit Target")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text("\(hitsCount)/\(completedBids.count)")
                                    .font(.caption)
                                    .fontWeight(.bold)
                                    .foregroundStyle(Theme.orange)
                            }
                            VStack(spacing: 2) {
                                Text("Target")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(String(format: "%.0f%%", target))
                                    .font(.caption)
                                    .fontWeight(.bold)
                                    .foregroundStyle(Theme.orange)
                            }

                            let daysArray = completedBids.compactMap { bid -> Int? in
                                guard let a = bid.acceptedDate, let c = bid.completedDate else { return nil }
                                return Calendar.current.dateComponents([.day], from: a, to: c).day
                            }
                            if !daysArray.isEmpty {
                                let avgDays = daysArray.reduce(0, +) / daysArray.count
                                VStack(spacing: 2) {
                                    Text("Avg Days")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text("\(avgDays)d")
                                        .font(.caption)
                                        .fontWeight(.bold)
                                        .foregroundStyle(.blue)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .padding(.horizontal)
                    }
                    .padding(.vertical, 12)
                    .background(Theme.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal)
                }

                if bids.isEmpty {
                    VStack(spacing: 16) {
                        Image(systemName: "chart.bar.fill")
                            .font(.system(size: 48))
                            .foregroundStyle(.tertiary)
                        Text("No completed bids yet")
                            .foregroundStyle(.secondary)
                        Text("Mark bids as completed to track your revenue")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.top, 40)
                }
            }
            .padding(.vertical)
        }
        .background(Theme.background)
        .navigationTitle("Stats Dashboard")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func formatCurrency(_ value: Double) -> String {
        if value >= 1000 {
            return String(format: "$%.0f", value)
        }
        return String(format: "$%.2f", value)
    }

    private func formatCompact(_ value: Double) -> String {
        if value >= 1000 {
            return String(format: "$%.0fk", value / 1000)
        }
        return String(format: "$%.0f", value)
    }
}

struct StatCard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .foregroundStyle(color)
                Spacer()
            }
            Text(value)
                .font(.title2)
                .fontWeight(.bold)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
