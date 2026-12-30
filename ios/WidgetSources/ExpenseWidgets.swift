// Home Screen and Lock Screen widgets.
//
// This file is not part of the Xcode project yet. docs/ios-setup.md explains
// how to add a Widget Extension target and use this file as its source.

import SwiftUI
import WidgetKit

// Must match the App Group on both targets and `iosAppGroup` in
// lib/services/quick_entry.dart.
private let appGroup = "group.com.whalespend.app"

/// A link the app opens on one of its quick entry screens. The "homeWidget"
/// marker is how the app recognises a link that comes from a widget.
private func link(_ target: String) -> URL {
  URL(string: "expensetracker://\(target)\(target.contains("?") ? "&" : "?")homeWidget")!
}

private let addExpense = link("add?type=expense")

/// A purchase made often. One tap on it records it again.
struct Repeat: Identifiable {
  let id: String
  let name: String
  let amount: String
}

struct SpendEntry: TimelineEntry {
  let date: Date
  let today: String
  let month: String
  var repeats: [Repeat] = []
}

struct SpendProvider: TimelineProvider {
  /// The app saves the figures together with the day they were worked out
  /// for. Once that day or month is over they are shown as zero.
  private func entry(at date: Date) -> SpendEntry {
    let store = UserDefaults(suiteName: appGroup)
    let zero = store?.string(forKey: "zero") ?? "–"
    let savedDay = store?.string(forKey: "day") ?? ""

    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    let day = formatter.string(from: date)

    let today = savedDay == day ? store?.string(forKey: "today") : nil
    let month = savedDay.prefix(7) == day.prefix(7) ? store?.string(forKey: "month") : nil
    // The app saves up to three, as repeat0_id, repeat0_name, repeat0_amount and so on.
    var repeats: [Repeat] = []
    for i in 0..<3 {
      if let id = store?.string(forKey: "repeat\(i)_id"), let name = store?.string(forKey: "repeat\(i)_name") {
        repeats.append(Repeat(id: id, name: name, amount: store?.string(forKey: "repeat\(i)_amount") ?? ""))
      }
    }
    return SpendEntry(date: date, today: today ?? zero, month: month ?? zero, repeats: repeats)
  }

  func placeholder(in context: Context) -> SpendEntry {
    SpendEntry(date: Date(), today: "–", month: "–")
  }

  func getSnapshot(in context: Context, completion: @escaping (SpendEntry) -> Void) {
    completion(entry(at: Date()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<SpendEntry>) -> Void) {
    let now = Date()
    let calendar = Calendar.current
    let midnight = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: now)!)
    completion(Timeline(entries: [entry(at: now), entry(at: midnight)], policy: .after(midnight)))
  }
}

private struct Stat: View {
  let label: String
  let value: String

  var body: some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(label).font(.caption).foregroundStyle(.secondary)
      // Hidden by iOS while the phone is locked.
      Text(value).privacySensitive().font(.headline).minimumScaleFactor(0.6).lineLimit(1)
    }
  }
}

private struct ActionButton: View {
  let title: String
  let symbol: String
  let tint: Color
  let target: URL

  var body: some View {
    Link(destination: target) {
      VStack(spacing: 3) {
        Image(systemName: symbol)
          .font(.body.weight(.semibold))
          .foregroundStyle(tint)
          .frame(width: 38, height: 38)
          .background(tint.opacity(0.16), in: Circle())
        Text(title).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
      }
      .frame(maxWidth: .infinity)
    }
  }
}

private struct RepeatRow: View {
  let item: Repeat

  var body: some View {
    let id = item.id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? item.id
    Link(destination: link("repeat?id=\(id)")) {
      HStack {
        Image(systemName: "arrow.clockwise.circle.fill").foregroundStyle(.indigo)
        Text(item.name).privacySensitive().font(.subheadline.weight(.semibold)).lineLimit(1)
        Spacer(minLength: 4)
        Text(item.amount).privacySensitive().font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 9)
      .background(.fill.secondary, in: RoundedRectangle(cornerRadius: 12))
    }
  }
}

struct ExpenseWidgetsView: View {
  @Environment(\.widgetFamily) private var family
  let entry: SpendEntry

  var body: some View {
    switch family {
    // Lock Screen
    case .accessoryCircular:
      ZStack {
        AccessoryWidgetBackground()
        Image(systemName: "plus").font(.title2.weight(.semibold))
      }
      .widgetURL(addExpense)
    case .accessoryRectangular:
      VStack(alignment: .leading, spacing: 2) {
        Label("Add expense", systemImage: "plus.circle.fill").font(.headline)
        Text("Today \(entry.today)").privacySensitive()
        Text("Month \(entry.month)").privacySensitive().foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .widgetURL(addExpense)
    case .accessoryInline:
      Label("Spent today \(entry.today)", systemImage: "plus.circle")
        .privacySensitive()
        .widgetURL(addExpense)

    // Home Screen
    case .systemMedium:
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 10) {
          Stat(label: "Spent today", value: entry.today)
          Stat(label: "This month", value: entry.month)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        VStack(spacing: 8) {
          HStack(spacing: 4) {
            ActionButton(title: "Expense", symbol: "minus", tint: .red, target: addExpense)
            ActionButton(title: "Income", symbol: "plus", tint: .green, target: link("add?type=income"))
          }
          HStack(spacing: 4) {
            ActionButton(title: "Scan", symbol: "doc.text.viewfinder", tint: .indigo, target: link("scan"))
            ActionButton(title: "Split", symbol: "arrow.triangle.branch", tint: .teal, target: link("split"))
          }
        }
        .frame(maxWidth: .infinity)
      }
    // The tall widget adds the purchases made most often.
    case .systemLarge:
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Stat(label: "Spent today", value: entry.today).frame(maxWidth: .infinity, alignment: .leading)
          Stat(label: "This month", value: entry.month).frame(maxWidth: .infinity, alignment: .leading)
        }
        HStack(spacing: 4) {
          ActionButton(title: "Expense", symbol: "minus", tint: .red, target: addExpense)
          ActionButton(title: "Income", symbol: "plus", tint: .green, target: link("add?type=income"))
          ActionButton(title: "Scan", symbol: "doc.text.viewfinder", tint: .indigo, target: link("scan"))
          ActionButton(title: "Split", symbol: "arrow.triangle.branch", tint: .teal, target: link("split"))
        }
        Text("Add again").font(.caption).foregroundStyle(.secondary)
        if entry.repeats.isEmpty {
          Text("Things you buy often show up here. One tap adds one again.")
            .font(.footnote)
            .foregroundStyle(.secondary)
        } else {
          ForEach(entry.repeats) { item in RepeatRow(item: item) }
        }
        Spacer(minLength: 0)
      }
    default:
      VStack(alignment: .leading, spacing: 8) {
        Stat(label: "Spent today", value: entry.today)
        Stat(label: "This month", value: entry.month)
        Spacer(minLength: 0)
        Label("Add expense", systemImage: "plus.circle.fill")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(.indigo)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .widgetURL(addExpense)
    }
  }
}

struct ExpenseWidgets: Widget {
  var body: some WidgetConfiguration {
    // The kind matches `_iosWidget` in lib/services/quick_entry.dart.
    StaticConfiguration(kind: "ExpenseWidgets", provider: SpendProvider()) { entry in
      ExpenseWidgetsView(entry: entry)
        .containerBackground(.fill.tertiary, for: .widget)
    }
    .configurationDisplayName("Quick add")
    .description("See today's spending and add an expense, income, receipt or shared bill in one tap.")
    .supportedFamilies([
      .systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline,
    ])
  }
}

@main
struct ExpenseWidgetsBundle: WidgetBundle {
  var body: some Widget {
    ExpenseWidgets()
  }
}
