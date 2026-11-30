import SwiftUI

struct SessionRecoveryView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let recovery: SessionRecoveryRecord
    let isPaired: Bool
    let isResuming: Bool
    let isRestoring: Bool
    let errorMessage: String?
    let onResume: () -> Void
    let onRestore: () -> Void
    let onAlreadyRestored: () -> Void
    let onCancel: () -> Void

    @State private var isConfirmingRestore = false

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                ScrollView(.vertical, showsIndicators: false) {
                    content
                }
                .frame(maxHeight: 540)
            } else {
                content
            }
        }
        .padding(.horizontal, dynamicTypeSize.isAccessibilitySize ? 20 : 26)
        .padding(.top, 12)
        .padding(.bottom, 24)
        .frame(maxWidth: 520)
        .roamGlassCard(cornerRadius: RoamGlassTokens.modalCornerRadius)
        .confirmationDialog(
            "Restore this iPhone's real location?",
            isPresented: $isConfirmingRestore,
            titleVisibility: .visible
        ) {
            Button("Restore Real Location", role: .destructive, action: onRestore)
            Button("Keep Recovery Options", role: .cancel) {}
        } message: {
            Text("Roam Control will reconnect only long enough to clear the simulated location. It will not start a new location or movement session.")
        }
    }

    private var content: some View {
        VStack(spacing: 20) {
            Capsule()
                .fill(.secondary.opacity(0.45))
                .frame(width: 38, height: 5)
                .accessibilityHidden(true)

            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: badgeColors,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(
                        width: dynamicTypeSize.isAccessibilitySize ? 66 : 78,
                        height: dynamicTypeSize.isAccessibilitySize ? 66 : 78
                    )

                Image(systemName: heroSymbol)
                    .font(.system(size: 31, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)

            VStack(spacing: 9) {
                Text("Previous Session Interrupted")
                    .font(.title2.bold())

                Text(summaryText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 10) {
                if let modeLabel = sessionModeLabel {
                    recoveryDetail(
                        title: "Session mode",
                        value: modeLabel,
                        symbol: heroSymbol
                    )
                }

                recoveryDetail(
                    title: lastPointLabel,
                    value: lastLocationValue,
                    symbol: "mappin.and.ellipse"
                )

                if let destination = recovery.destination, recovery.isRouteSession {
                    recoveryDetail(
                        title: "Destination",
                        value: destination.name,
                        symbol: "flag.checkered"
                    )
                }

                recoveryDetail(
                    title: "Last active",
                    value: recovery.updatedAt.formatted(date: .abbreviated, time: .shortened),
                    symbol: "clock"
                )
            }
            .padding(14)
            .roamGlassSubcard(cornerRadius: 18)

            if isResuming || isRestoring {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(
                        isRestoring
                            ? "Restoring this iPhone's real location…"
                            : resumingProgressText
                    )
                    .font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)

                Button("Cancel Restoration", role: .cancel, action: onCancel)
                    .foregroundStyle(.secondary)
            } else {
                Button(action: onResume) {
                    Label(resumeTitle, systemImage: resumeSymbol)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!isPaired)

                Button(role: .destructive) {
                    isConfirmingRestore = true
                } label: {
                    Label("Restore Real Location", systemImage: "location.slash.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(!isPaired)

                Button("My Real Location Is Already Back", action: onAlreadyRestored)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if !isPaired {
                Label("Pair this iPhone before resuming or restoring the session.", systemImage: "iphone.and.arrow.forward")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text("Restoring reconnects only long enough to clear the simulated location. Nothing starts automatically. Keep Roam Control open until it finishes.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var badgeColors: [Color] {
        if recovery.isJoystickSession {
            return [.blue, .indigo]
        }
        return [.orange, .pink]
    }

    private var heroSymbol: String {
        if let mode = recovery.resolvedMovementMode, recovery.isRouteSession {
            return mode.systemImage
        }
        if recovery.isJoystickSession {
            return "gamecontroller.fill"
        }
        return "location.fill"
    }

    private var sessionModeLabel: String? {
        if let mode = recovery.resolvedMovementMode, recovery.isRouteSession {
            if let origin = recovery.routeOrigin {
                switch origin {
                case .appleMaps:
                    return "\(mode.defaultTitle) Route"
                case .manualPoints:
                    return "\(mode.defaultTitle) (Manual Route)"
                case .freehand:
                    return "\(mode.defaultTitle) (Freehand Route)"
                case .gpx:
                    return "\(mode.defaultTitle) (GPX Route)"
                }
            }
            return "\(mode.defaultTitle) Route"
        }
        if recovery.isJoystickSession {
            return "Joystick"
        }
        return nil
    }

    private var lastPointLabel: String {
        if recovery.isRouteSession || recovery.isJoystickSession {
            return "Last saved point"
        }
        return "Last location"
    }

    private var lastLocationValue: String {
        let trimmed = recovery.lastReportedLocation.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        return BiDiIsolation.isolateCoordinate(
            latitude: recovery.lastReportedLocation.latitude,
            longitude: recovery.lastReportedLocation.longitude
        )
    }

    private var summaryText: String {
        if recovery.isRouteSession, let mode = recovery.resolvedMovementMode {
            let destinationLabel = recovery.destination?.name ?? "your destination"
            return "Roam Control closed before it could confirm that the simulated \(mode.defaultTitle.lowercased()) route to \(destinationLabel) ended. Continue from the last saved point or restore this iPhone's real location."
        }

        if recovery.isJoystickSession {
            return "Roam Control closed before it could confirm that the joystick session ended. Resume joystick control from the last saved point or restore this iPhone's real location."
        }

        return "Roam Control closed before it could confirm that the simulated location at \(lastLocationValue) ended. Choose what this iPhone should do next."
    }

    private var resumeTitle: String {
        if let mode = recovery.resolvedMovementMode, recovery.isRouteSession {
            return mode.defaultResumeActionTitle
        }
        if recovery.isJoystickSession {
            return "Resume Joystick"
        }
        return "Resume Location"
    }

    private var resumeSymbol: String {
        if let mode = recovery.resolvedMovementMode, recovery.isRouteSession {
            return mode.systemImage
        }
        if recovery.isJoystickSession {
            return "gamecontroller.fill"
        }
        return "arrow.clockwise"
    }

    private var resumingProgressText: String {
        if let mode = recovery.resolvedMovementMode, recovery.isRouteSession {
            return "Preparing remaining \(mode.defaultTitle.lowercased()) route…"
        }
        if recovery.isJoystickSession {
            return "Resuming joystick session…"
        }
        return "Resuming location…"
    }

    private func recoveryDetail(title: String, value: String, symbol: String) -> some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                HStack(alignment: .top, spacing: 11) {
                    Image(systemName: symbol)
                        .foregroundStyle(.blue)
                        .frame(width: 22)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(value)
                            .font(.caption.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 11) {
                    Image(systemName: symbol)
                        .foregroundStyle(.blue)
                        .frame(width: 22)

                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Spacer(minLength: 8)

                    Text(value)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(value)")
    }
}
