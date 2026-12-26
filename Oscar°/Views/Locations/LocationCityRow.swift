import SwiftUI

struct LocationCityRow: View {
    @ObservedObject var city: City
    let isNotificationPlace: Bool
    let conditions: CityConditions?
    let isSelected: Bool
    let backdropPaused: Bool
    let onSelect: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onToggleDefault: () -> Void
    let onNotifyHere: (() -> Void)?

    var body: some View {
        Button(action: onSelect) {
            CityCard(
                personalization: city.personalization,
                isDefault: city.isDefault,
                isNotificationPlace: isNotificationPlace,
                conditions: conditions,
                isSelected: isSelected,
                backdropPaused: backdropPaused
            )
        }
        .buttonStyle(LocationCardButtonStyle())
        .placeRowActions(isDefault: city.isDefault, onEdit: onEdit, onToggleDefault: onToggleDefault, onNotifyHere: onNotifyHere, onDelete: onDelete)
        .listRowStyling()
    }
}
