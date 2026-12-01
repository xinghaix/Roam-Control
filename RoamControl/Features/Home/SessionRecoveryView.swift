import SwiftUI

struct SessionRecoveryView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale

    let recovery: SessionRecoveryRecord
    let isPaired: Bool
    let isResuming: Bool
    let isRestoring: Bool
    let errorMessage: String?
    let onResume: () -> Void
    let onRestore: () -> Void
    let onAlreadyRestored: () -> Void
    let onCancel: () -> Void
    var onOpenPairingSetup: (() -> Void)? = nil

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
                        title: AppLocalization.string("Session mode"),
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
                        title: AppLocalization.string("Destination"),
                        value: destination.name,
                        symbol: "flag.checkered"
                    )
                }

                recoveryDetail(
                    title: AppLocalization.string("Last active"),
                    value: recovery.updatedAt.formatted(
                        Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale)
                    ),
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
                            ? AppLocalization.string("Restoring this iPhone's real location…")
                            : resumingProgressText
                    )
                    .font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)

                Button("Cancel Restoration", role: .cancel, action: onCancel)
                    .foregroundStyle(.secondary)
            } else if !isPaired, let onOpenPairingSetup {
                Button(action: onOpenPairingSetup) {
                    Label("Pair This iPhone", systemImage: "iphone.and.arrow.forward")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button("My Real Location Is Already Back", action: onAlreadyRestored)
                    .font(.subheadline)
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
                Text(TunnelMessageLocalizer.localize(errorMessage))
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
                    return AppLocalization.format("%@ Route", mode.localizedTitle)
                case .manualPoints:
                    return AppLocalization.format("%@ (Manual Route)", mode.localizedTitle)
                case .freehand:
                    return AppLocalization.format("%@ (Freehand Route)", mode.localizedTitle)
                case .gpx:
                    return AppLocalization.format("%@ (GPX Route)", mode.localizedTitle)
                }
            }
            return AppLocalization.format("%@ Route", mode.localizedTitle)
        }
        if recovery.isJoystickSession {
            return AppLocalization.string("Joystick")
        }
        return nil
    }

    private var lastPointLabel: String {
        if recovery.isRouteSession || recovery.isJoystickSession {
            return AppLocalization.string("Last saved point")
        }
        return AppLocalization.string("Last location")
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
            let destinationLabel = recovery.destination?.name ?? AppLocalization.string("your destination")
            switch mode {
            case .walking:
                return AppLocalization.format(
                    "Roam Control closed before it could confirm that the simulated walking route to %@ ended. Continue from the last saved point or restore this iPhone's real location.",
                    destinationLabel
                )
            case .cycling:
                return AppLocalization.format(
                    "Roam Control closed before it could confirm that the simulated cycling route to %@ ended. Continue from the last saved point or restore this iPhone's real location.",
                    destinationLabel
                )
            case .driving:
                return AppLocalization.format(
                    "Roam Control closed before it could confirm that the simulated driving route to %@ ended. Continue from the last saved point or restore this iPhone's real location.",
                    destinationLabel
                )
            }
        }

        if recovery.isJoystickSession {
            return AppLocalization.string("Roam Control closed before it could confirm that the joystick session ended. Resume joystick control from the last saved point or restore this iPhone's real location.")
        }

        return AppLocalization.format(
            "Roam Control closed before it could confirm that the simulated location at %@ ended. Choose what this iPhone should do next.",
            lastLocationValue
        )
    }

    private var resumeTitle: String {
        if let mode = recovery.resolvedMovementMode, recovery.isRouteSession {
            return mode.localizedResumeActionTitle
        }
        if recovery.isJoystickSession {
            return AppLocalization.string("Resume Joystick")
        }
        return AppLocalization.string("Resume Location")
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
            switch mode {
            case .walking:
                return AppLocalization.string("Preparing remaining walking route…")
            case .cycling:
                return AppLocalization.string("Preparing remaining cycling route…")
            case .driving:
                return AppLocalization.string("Preparing remaining driving route…")
            }
        }
        if recovery.isJoystickSession {
            return AppLocalization.string("Resuming joystick session…")
        }
        return AppLocalization.string("Resuming location…")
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
        .accessibilityLabel(AppLocalization.format("%@, %@", title, value))
    }
}
