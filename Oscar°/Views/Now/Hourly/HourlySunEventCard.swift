import SwiftUI

struct HourlySunEventCard: View {
  let item: HourlySunEventItem
  @ScaledMetric(relativeTo: .body) private var fontSize: CGFloat = 18
  @ScaledMetric(relativeTo: .body) private var width = HourlyForecastCard.cardWidth

  var body: some View {
    VStack {
      Text(item.time)
        .foregroundStyle(.primary)
        .bold()
        .lineLimit(1)
        .minimumScaleFactor(0.75)
      Text(item.weekday)
        .font(.footnote)
        .foregroundStyle(.white.opacity(0.72))
        .padding(.top, 3)
      Image(item.kind.imageName)
        .resizable()
        .scaledToFit()
        .frame(width: 45, height: 45)
        .frame(width: 35, height: 35)
        .padding(.top, 1)
        .accessibilityHidden(true)
      Text(verbatim: "0°")
        .hidden()
    }
    .font(.system(size: fontSize))
    .padding(.horizontal, 12)
    .padding(.vertical, 12)
    .frame(width: width)
    .cardBackground()
    .clipShape(.rect(cornerRadius: 10))
    .cardBorder()
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(["\(item.kind.title) \(item.time)", item.weekday].joined(separator: ", "))
  }
}
