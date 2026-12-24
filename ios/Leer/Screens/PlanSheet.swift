import LeerCore
import SwiftUI

extension Day {
    /// The day of here that is written like this.
    static func here(_ day: String) -> Date? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? Calendar(identifier: .gregorian).date(from: DateComponents(year: p[0], month: p[1], day: p[2])) : nil
    }
    /// "5 de enero", and with its year when it is far enough to be in doubt.
    static func said(_ day: String) -> String? {
        guard let d = here(day) else { return nil }
        let short = Date.FormatStyle.dateTime.day().month(.wide).locale(Language.locale)
        return d.formatted(abs(d.timeIntervalSinceNow) > 300 * 86_400 ? short.year() : short)
    }
}

extension Goal {
    var text: String {
        if late { return tr("El plazo acabó el \(Day.said(until) ?? until)") }
        return met ? tr("Por hoy ya has cumplido con el plan") : tr("Hoy, hasta el \(Format.percent(upTo))")
    }
}

/// The day to have a book finished by, and what that asks of each day.
struct PlanSheet: View {
    let book: Book, progress: Double, plan: Plan?
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var day: Date

    init(book: Book, progress: Double, plan: Plan?) {
        self.book = book; self.progress = progress; self.plan = plan
        let now = Date(), before = plan.flatMap { Day.here($0.until) }.flatMap { $0 >= Calendar.current.startOfDay(for: now) ? $0 : nil }
        _day = State(initialValue: before ?? Calendar.current.date(byAdding: .day, value: 13, to: now) ?? now)
    }
    private var until: String { Day.of(Int64(day.timeIntervalSince1970 * 1000)) }
    private var days: Int { max(1, (Day.between(Day.today(), until) ?? 0) + 1) }
    private var range: ClosedRange<Date> { let now = Calendar.current.startOfDay(for: Date()); return now...(Calendar.current.date(byAdding: .year, value: 2, to: now) ?? now) }
    /// The weeks from Monday, as in the rest of the app.
    private var weeks: Calendar { var c = Calendar(identifier: .gregorian); c.locale = Language.locale; c.firstWeekday = 2; return c }
    private var share: String { ((1 - progress) / Double(days)).formatted(.percent.precision(.fractionLength(1)).locale(Language.locale)) }

    var body: some View {
        NavigationStack {
            PageForm {
                Section {
                    DatePicker(tr("Terminar para un día"), selection: $day, in: range, displayedComponents: .date).datePickerStyle(.graphical).environment(\.locale, Language.locale).environment(\.calendar, weeks)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("Lo terminarás el \(Day.said(until) ?? until)")).font(.headline)
                        Text(tr("Son \(share) del libro al día.")).font(.subheadline).foregroundStyle(Color.quiet)
                    }
                    .padding(.vertical, 4)
                } footer: { Text(tr("Verás en la ficha y en la pantalla de inicio hasta dónde leer cada día, también en tus otros dispositivos.")) }
                if plan != nil { Section { Button(tr("Quitar el plan"), role: .destructive) { save(nil) } } }
            }
            .navigationTitle(book.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("Guardar")) { save(until) } }
            }
        }
    }
    private func save(_ day: String?) {
        Task { await model.store?.setPlan(book.id, until: day, progress: progress); dismiss() }
    }
}
