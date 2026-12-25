import SwiftUI

struct ClassicPinstripes: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: 0xCBD2D9)))
            var stripes = Path()
            for x in stride(from: 0, to: size.width, by: 7) {
                stripes.addRect(CGRect(x: x, y: 0, width: 4, height: size.height))
            }
            context.fill(stripes, with: .color(Color(hex: 0xC5CCD4)))
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct ClassicNavigationBar: View {
    let title: LocalizedStringKey
    let backTitle: LocalizedStringKey
    let onBack: () -> Void

    var body: some View {
        ZStack {
            Text(title)
                .font(.custom("HelveticaNeue-Bold", fixedSize: 20))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.5), radius: 0, y: -1)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Button(action: onBack) {
                Text(backTitle)
                    .font(.custom("HelveticaNeue-Bold", fixedSize: 12))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.45), radius: 0, y: -1)
                    .lineLimit(1)
                    .padding(.leading, 17)
                    .padding(.trailing, 8)
                    .frame(height: 30)
                    .background { ClassicBackArrow().fill(Self.backFill) }
                    .frame(height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 7)
        }
        .frame(height: 56)
        .background {
            Self.barFill
                .overlay(alignment: .top) { Color.white.opacity(0.5).frame(height: 1) }
                .overlay(alignment: .bottom) { Color(hex: 0x2D3A4D).frame(height: 1) }
                .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
                .ignoresSafeArea(edges: [.top, .horizontal])
        }
    }

    private static let barFill = LinearGradient(stops: [
        .init(color: Color(hex: 0xB4C0D0), location: 0),
        .init(color: Color(hex: 0x8EA1BA), location: 0.5),
        .init(color: Color(hex: 0x7B90AC), location: 0.5),
        .init(color: Color(hex: 0x6C84A4), location: 1),
    ], startPoint: .top, endPoint: .bottom)

    private static let backFill = LinearGradient(stops: [
        .init(color: Color(hex: 0x91A5C0), location: 0),
        .init(color: Color(hex: 0x6080A8), location: 0.5),
        .init(color: Color(hex: 0x4F6F98), location: 0.5),
        .init(color: Color(hex: 0x48668E), location: 1),
    ], startPoint: .top, endPoint: .bottom)
}

private struct ClassicBackArrow: Shape {
    func path(in rect: CGRect) -> Path {
        let tip: CGFloat = 13
        let radius: CGFloat = 5
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX + tip, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.maxY), radius: radius)
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY), radius: radius)
        path.addLine(to: CGPoint(x: rect.minX + tip, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

struct ClassicSwitchStyle: ToggleStyle {
    let isLocked: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.label
            Spacer(minLength: 8)
            HStack(spacing: 0) {
                Text("EIN")
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.35), radius: 0, y: -1)
                    .modifier(SwitchWord(alignment: .leading, fill: Self.onFill))
                Text("AUS")
                    .foregroundStyle(Color(hex: 0x7A7A7A))
                    .modifier(SwitchWord(alignment: .trailing, fill: Self.offFill))
            }
            .overlay { knob }
            .offset(x: configuration.isOn ? 0 : -52)
            .frame(width: 79, height: 27, alignment: .leading)
            .clipShape(.capsule)
            .overlay { Capsule().strokeBorder(Color(hex: configuration.isOn ? 0x2A5AA0 : 0xA1A1A1), lineWidth: 1) }
            .padding(.vertical, 8.5)
            .contentShape(.rect)
            .onTapGesture {
                if !isLocked { configuration.isOn.toggle() }
            }
            .animation(.easeOut(duration: 0.18), value: configuration.isOn)
        }
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.switch)
                .disabled(isLocked)
        }
    }

    private var knob: some View {
        Circle()
            .fill(LinearGradient(colors: [Color(hex: 0xCFCFCF), Color(hex: 0xFBFBFB)], startPoint: .top, endPoint: .bottom))
            .overlay { Circle().strokeBorder(Color(hex: 0x9A9A9A), lineWidth: 1) }
            .overlay {
                if isLocked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(hex: 0x7D7D7D))
                }
            }
            .frame(width: 27, height: 27)
    }

    private static let onFill = LinearGradient(colors: [Color(hex: 0x1C5FC2), Color(hex: 0x5A9FF0)], startPoint: .top, endPoint: .bottom)
    private static let offFill = LinearGradient(colors: [Color(hex: 0xE0E0E0), Color(hex: 0xFDFDFD)], startPoint: .top, endPoint: .bottom)
}

private struct SwitchWord: ViewModifier {
    let alignment: Alignment
    let fill: LinearGradient

    func body(content: Content) -> some View {
        content
            .font(.custom("HelveticaNeue-Bold", fixedSize: 15))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 5)
            .frame(width: 52, height: 27)
            .frame(width: 65.5, alignment: alignment)
            .background(fill.shadow(.inner(color: .black.opacity(0.3), radius: 1.5, y: 1)))
    }
}
