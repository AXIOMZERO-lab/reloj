import SwiftUI

extension FacePalette {
    var primary: Color {
        switch self {
        case .ultraviolet: return Color(red: 0.71, green: 0.53, blue: 1)
        case .aurora: return Color(red: 0.32, green: 0.94, blue: 0.65)
        case .solar: return Color(red: 1, green: 0.66, blue: 0.26)
        case .ice: return Color(red: 0.52, green: 0.82, blue: 1)
        case .nocturne: return Color(red: 0.94, green: 0.31, blue: 0.34)
        }
    }
    var secondary: Color {
        switch self {
        case .ultraviolet: return Color(red: 0.28, green: 0.91, blue: 0.87)
        case .aurora: return Color(red: 0.49, green: 0.69, blue: 1)
        case .solar: return Color(red: 1, green: 0.88, blue: 0.53)
        case .ice: return Color(red: 0.76, green: 0.83, blue: 1)
        case .nocturne: return Color(red: 1, green: 0.65, blue: 0.38)
        }
    }
}

struct MorphFace: View {
    let preferences: FacePreferences
    let date: Date
    var reduced = false
    var battery: Double? = nil
    var altitude: Double? = nil
    var heading: Double? = nil

    private var primary: Color { preferences.palette.primary }
    private var secondary: Color { preferences.palette.secondary }
    private var visibility: Double { reduced ? 0.5 : 1 }
    private var parts: DateComponents { Calendar.current.dateComponents([.hour, .minute, .second], from: date) }
    private var time: String {
        let h = parts.hour ?? 0
        let hour = preferences.use24Hour ? h : (h % 12 == 0 ? 12 : h % 12)
        return String(format: "%02d:%02d", hour, parts.minute ?? 0)
    }
    private var seconds: String { String(format: "%02d", parts.second ?? 0) }
    private var day: String { date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) }

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, max(1, geo.size.height - 24))
            VStack(spacing: 5) {
                ZStack {
                    switch preferences.style {
                    case .orbital: orbital(size)
                    case .pulse: pulse(size)
                    case .monolith: monolith(size)
                    case .kinetic: kinetic(size)
                    }
                }.frame(width: size, height: size)
                HStack(spacing: 4) {
                    data("battery.75percent", battery.map { "\(Int($0 * 100))%" } ?? "—")
                    Spacer(minLength: 1)
                    data("location.north.line", heading.map { "\(Int($0.rounded()))°" } ?? "—")
                    Spacer(minLength: 1)
                    data("mountain.2", altitude.map { "\(Int($0.rounded()))m" } ?? "—")
                }.font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(secondary.opacity(reduced ? 0.5 : 0.9))
                    .padding(.horizontal, 4)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .center)
        }.background(Color.black).accessibilityElement(children: .combine)
    }

    private func data(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 3) { Image(systemName: icon); Text(text).lineLimit(1).minimumScaleFactor(0.65) }
    }

    private func timeLabel(_ size: CGFloat, color: Color = .white) -> some View {
        VStack(spacing: 3) {
            Text(time)
                .font(.system(size: size, weight: .heavy, design: .rounded))
                .monospacedDigit().foregroundStyle(color.opacity(reduced ? 0.65 : 1))
                .lineLimit(1).minimumScaleFactor(0.65)
            if preferences.showSeconds && !reduced {
                Text(seconds + (preferences.use24Hour ? "" : ((parts.hour ?? 0) < 12 ? " AM" : " PM")))
                    .font(.system(size: max(10, size * 0.3), weight: .medium, design: .monospaced))
                    .foregroundStyle(secondary)
            }
            Text(day.uppercased()).font(.system(size: max(9, size * 0.19), weight: .semibold, design: .monospaced))
                .foregroundStyle(primary.opacity(visibility)).lineLimit(1).minimumScaleFactor(0.65)
        }
    }

    private func orbital(_ s: CGFloat) -> some View {
        ZStack {
            Circle().stroke(primary.opacity(0.25 * visibility), lineWidth: 1).padding(s * 0.05)
            Circle().stroke(secondary.opacity(0.15 * visibility), lineWidth: 1).padding(s * 0.15)
            ForEach(0..<12) { i in
                let fraction = Double(i) / 12
                let phase = reduced ? 0 : Double(parts.second ?? 0) * 0.025
                let angle = fraction * 2 * Double.pi + phase
                let radius = s * (i.isMultiple(of: 3) ? 0.39 : 0.45)
                let color = i.isMultiple(of: 3) ? primary : secondary
                Circle().fill(color.opacity((i.isMultiple(of: 3) ? 0.8 : 0.45) * visibility))
                    .frame(width: s * (i.isMultiple(of: 3) ? 0.085 : 0.035), height: s * (i.isMultiple(of: 3) ? 0.085 : 0.035))
                    .offset(x: radius * CGFloat(cos(angle)), y: radius * CGFloat(sin(angle)))
            }
            timeLabel(s * 0.23).padding(s * 0.20)
        }
    }

    private func pulse(_ s: CGFloat) -> some View {
        ZStack {
            Circle().stroke(primary.opacity(0.18 * visibility), lineWidth: 3).padding(s * 0.04)
            Circle().trim(from: 0, to: CGFloat(parts.minute ?? 0) / 60)
                .stroke(primary.opacity(visibility), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90)).padding(s * 0.04)
            Circle().trim(from: 0, to: reduced ? 0 : CGFloat(parts.second ?? 0) / 60)
                .stroke(secondary.opacity(visibility), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90)).padding(s * 0.11)
            ForEach(0..<24) { i in
                Capsule().fill(i.isMultiple(of: 4) ? primary.opacity(visibility) : primary.opacity(0.25 * visibility))
                    .frame(width: 1.5, height: i.isMultiple(of: 4) ? 8 : 4)
                    .offset(y: -s * 0.36).rotationEffect(.degrees(Double(i) * 15))
            }
            timeLabel(s * 0.25).padding(s * 0.2)
        }
    }

    private func monolith(_ s: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack { Text("MORPH").tracking(2); Spacer(); Circle().fill(primary.opacity(visibility)).frame(width: 6, height: 6) }
                .font(.system(size: s * 0.065, weight: .semibold, design: .monospaced))
                .foregroundStyle(primary.opacity(visibility))
            Rectangle().fill(primary.opacity(0.4 * visibility)).frame(height: 1)
            Spacer(minLength: 2)
            Text(time).font(.system(size: s * 0.31, weight: .black, design: .monospaced))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                .foregroundStyle(Color.white.opacity(reduced ? 0.65 : 1))
            if preferences.showSeconds && !reduced {
                Text(seconds + " SEC").font(.system(size: s * 0.09, weight: .semibold, design: .monospaced)).foregroundStyle(secondary)
            }
            Text(day.uppercased()).font(.system(size: s * 0.085, weight: .medium, design: .monospaced))
                .foregroundStyle(primary.opacity(visibility)).lineLimit(1)
            Spacer(minLength: 2)
            Rectangle().fill(primary.opacity(0.4 * visibility)).frame(height: 1)
            if let battery {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(primary.opacity(0.15 * visibility))
                        Capsule().fill(secondary.opacity(visibility)).frame(width: geo.size.width * min(1, max(0, battery)))
                    }
                }.frame(height: 3)
            }
        }.padding(s * 0.10)
    }

    private func kinetic(_ s: CGFloat) -> some View {
        ZStack {
            Circle().stroke(primary.opacity(0.3 * visibility), lineWidth: 1).padding(s * 0.035)
            Circle().stroke(secondary.opacity(0.24 * visibility), lineWidth: 2).padding(s * 0.18)
            ForEach(0..<60) { i in
                Capsule().fill(i.isMultiple(of: 5) ? primary.opacity(visibility) : primary.opacity(0.22 * visibility))
                    .frame(width: i.isMultiple(of: 5) ? 2 : 1, height: i.isMultiple(of: 5) ? s * 0.065 : s * 0.026)
                    .offset(y: -s * 0.43).rotationEffect(.degrees(Double(i) * 6))
            }
            Text("MORPH").font(.system(size: s * 0.06, weight: .bold, design: .monospaced))
                .foregroundStyle(primary.opacity(visibility)).offset(y: -s * 0.24)
            Text(time).font(.system(size: s * 0.095, weight: .semibold, design: .monospaced))
                .monospacedDigit().foregroundStyle(Color.white.opacity(visibility)).offset(y: s * 0.25)
            hand(length: s * 0.24, width: 5, angle: Double((parts.hour ?? 0) % 12) * 30 + Double(parts.minute ?? 0) * 0.5, color: primary)
            hand(length: s * 0.35, width: 3, angle: Double(parts.minute ?? 0) * 6, color: .white)
            if preferences.showSeconds && !reduced {
                hand(length: s * 0.39, width: 1.5, angle: Double(parts.second ?? 0) * 6, color: secondary)
            }
            Circle().fill(secondary.opacity(visibility)).frame(width: 7, height: 7)
        }
    }

    private func hand(length: CGFloat, width: CGFloat, angle: Double, color: Color) -> some View {
        Capsule().fill(color.opacity(visibility)).frame(width: width, height: length)
            .offset(y: -length / 2).rotationEffect(.degrees(angle))
    }
}
