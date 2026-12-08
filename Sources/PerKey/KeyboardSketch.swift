import SwiftUI

/// A small stylised keyboard showing how the letters are arranged in the
/// selected layout. It is a drawing, not a screenshot: it uses the same blue
/// accent as the app icon.
struct KeyboardSketch: View {
    let layoutID: String
    var layoutName: String = ""

    private let unit: CGFloat = 20
    private let keyHeight: CGFloat = 18
    private let gap: CGFloat = 2

    private var caption: String {
        [layoutName, LayoutFamily(layoutID).name, LayoutFamily(layoutID).isISO ? "ISO" : "ANSI"]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    var body: some View {
        let family = LayoutFamily(layoutID)

        VStack(spacing: gap) {
            HStack(spacing: gap) {
                ForEach(Array("`1234567890-="), id: \.self) { character in
                    key(String(character), units: 1)
                }
                key("⌫", units: 1)
            }

            HStack(spacing: gap) {
                key("⇥", units: 1.5)
                ForEach(family.top, id: \.self) { letter in
                    key(letter, units: 1, accent: true)
                }
                key("⏎", units: 1.5)
            }

            HStack(spacing: gap) {
                key("⇪", units: 1.75)
                ForEach(family.home, id: \.self) { letter in
                    key(letter, units: 1)
                }
                key("⏎", units: 2.25)
            }

            HStack(spacing: gap) {
                key("⇧", units: family.isISO ? 2.25 : 2.75)
                if family.isISO {
                    key("<>", units: 1)
                }
                ForEach(family.bottom, id: \.self) { letter in
                    key(letter, units: 1)
                }
                key("⇧", units: family.isISO ? 1.75 : 1.75)
            }

            HStack(spacing: gap) {
                key("fn", units: 1.25)
                key("⌃", units: 1.25)
                key("⌥", units: 1.25)
                key("⌘", units: 1.25)
                key("", units: 5.25)
                key("⌘", units: 1.25)
                key("⌥", units: 1.25)
            }
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .overlay(alignment: .bottomTrailing) {
            Text(caption)
                .font(.system(size: 8, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.trailing, 9)
                .padding(.bottom, 3)
        }
        .accessibilityLabel(caption)
    }

    private func key(_ label: String, units: CGFloat, accent: Bool = false) -> some View {
        let width = units * (unit + gap) - gap
        return RoundedRectangle(cornerRadius: 4.5, style: .continuous)
            .fill(accent ? Color.perkeyBlue.opacity(0.85) : Color.primary.opacity(0.11))
            .overlay(
                Text(label)
                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(accent ? Color.white : Color.primary.opacity(0.65))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 1)
            )
            .frame(width: width, height: keyHeight)
    }
}

private struct LayoutFamily {
    let top: [String]
    let home: [String]
    let bottom: [String]
    let isISO: Bool
    let name: String

    init(_ id: String) {
        let lower = id.lowercased()

        // US and ABC are ANSI; everything else is drawn with the ISO shape,
        // which is what European keyboards use.
        let ansi = lower.contains("keylayout.us")
            || lower.contains("keylayout.abc")
            || lower.contains("keylayout.usExtended")
        isISO = !ansi

        if lower.contains("azerty") || lower.contains("french") || lower.contains("belgian") {
            top = Array("AZERTYUIOP").map(String.init)
            home = Array("QSDFGHJKLM").map(String.init)
            bottom = Array("WXCVBN").map(String.init)
            name = "AZERTY"
        } else if lower.contains("german") || lower.contains("swiss")
                    || lower.contains("czech") || lower.contains("slovak")
                    || lower.contains("hungarian") {
            top = Array("QWERTZUIOP").map(String.init)
            home = Array("ASDFGHJKL").map(String.init)
            bottom = Array("YXCVBNM").map(String.init)
            name = "QWERTZ"
        } else if lower.contains("russian") || lower.contains("ukrainian")
                    || lower.contains("bulgarian") {
            top = Array("ЙЦУКЕНГШЩЗ").map(String.init)
            home = Array("ФЫВАПРОЛД").map(String.init)
            bottom = Array("ЯЧСМИТЬ").map(String.init)
            name = "ЙЦУКЕН"
        } else {
            top = Array("QWERTYUIOP").map(String.init)
            home = Array("ASDFGHJKL").map(String.init)
            bottom = Array("ZXCVBNM").map(String.init)
            name = "QWERTY"
        }
    }
}
