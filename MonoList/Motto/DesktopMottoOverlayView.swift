import AppKit
import SwiftUI

struct DesktopMottoBackdropView: NSViewRepresentable {
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = .hudWindow
        nsView.blendingMode = .behindWindow
        nsView.state = .active
        nsView.layer?.cornerRadius = cornerRadius
        nsView.layer?.masksToBounds = true
    }
}

struct DesktopMottoOverlayView: View {
    let item: DesktopMottoItem
    let isEditingLayout: Bool
    let isHoveringInteractive: Bool

    var body: some View {
        ZStack {
            if item.style == .card {
                ZStack {
                    DesktopMottoBackdropView(cornerRadius: 14)
                        .opacity(0.92)
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
                }
            } else if item.style == .whiteCard {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.white.opacity(0.96))
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.5)
                }
            }

            Text(item.displayText)
                .font(.system(
                    size: item.textSize.pointSize,
                    weight: item.style == .card ? .medium : .semibold,
                    design: .default
                ))
                .foregroundStyle(resolvedTextColor)
                .multilineTextAlignment(resolvedMultilineAlignment)
                .lineSpacing(max(4, item.textSize.pointSize * 0.16))
                .minimumScaleFactor(0.45)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: resolvedFrameAlignment)
                .padding(.horizontal, item.style.isCardContainer ? 22 : 10)
                .padding(.vertical, item.style.isCardContainer ? 16 : 8)
                .shadow(
                    color: item.style == .plainText ? Color.black.opacity(0.42) : .clear,
                    radius: item.style == .plainText ? 7 : 0,
                    x: 0,
                    y: item.style == .plainText ? 2 : 0
                )
                .shadow(
                    color: item.style == .plainText ? Color.black.opacity(0.20) : .clear,
                    radius: item.style == .plainText ? 1.5 : 0,
                    x: 0,
                    y: item.style == .plainText ? 1 : 0
                )

            if isEditingLayout {
                editingChrome
            } else if isHoveringInteractive {
                hoverChrome
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var resolvedTextColor: Color {
        switch item.style {
        case .card:
            return .primary
        case .whiteCard:
            return Color(red: 0.08, green: 0.08, blue: 0.09)
        case .plainText:
            return Color.white.opacity(0.94)
        }
    }

    private var resolvedMultilineAlignment: TextAlignment {
        switch item.alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    private var resolvedFrameAlignment: Alignment {
        switch item.alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    private var editingChrome: some View {
        let radius: CGFloat = item.style.isCardContainer ? 14 : 12
        return ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(item.style == .plainText ? Color.black.opacity(0.18) : Color.clear)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(
                    item.style == .whiteCard ? Color.black.opacity(0.35) : Color.primary.opacity(0.45),
                    style: StrokeStyle(lineWidth: 1, dash: [5, 4])
                )

            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.black.opacity(0.55)))
                }
            }
            .padding(6)
        }
    }

    private var hoverChrome: some View {
        let radius: CGFloat = item.style.isCardContainer ? 14 : 12
        let borderColor = item.style == .whiteCard
            ? Color.black.opacity(0.20)
            : Color.white.opacity(0.24)
        return ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(borderColor, lineWidth: 0.75)

            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(width: 17, height: 17)
                        .background(Circle().fill(Color.black.opacity(0.32)))
                }
            }
            .padding(6)
        }
    }
}
