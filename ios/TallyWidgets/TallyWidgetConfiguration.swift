//
//  TallyWidgetConfiguration.swift
//  TallyWidgets
//

import AppIntents

enum TallyWidgetLayout: String, CaseIterable, AppEnum {
    case today
    case grid

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Layout")
    static var caseDisplayRepresentations: [TallyWidgetLayout: DisplayRepresentation] = [
        .today: DisplayRepresentation(title: "Today Section"),
        .grid: DisplayRepresentation(title: "Square Grid")
    ]
}

struct TallyWidgetConfigurationIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Tally Widget"
    static var description = IntentDescription("Choose between the Today section layout and the square activity grid.")

    @Parameter(title: "Layout", default: .today)
    var layout: TallyWidgetLayout

    init() {}

    init(layout: TallyWidgetLayout) {
        self.layout = layout
    }
}
