import SwiftUI
import MapKit

// MARK: - RouteGeniusView

/// Main Route Genius screen. Presented as a sheet from the Training Plan tab.
///
/// Flow:
///   1. User picks distance, route type, and starting point.
///   2. Taps "Generate Route" → Apple Maps walking directions (or OpenRouteService,
///      when the runner has added a key in Settings).
///   3. Route appears on a map with turn-by-turn steps below.
///   4. User can save the route (name prompt) or regenerate.
struct RouteGeniusView: View {

    @State var viewModel: RouteGeniusViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showSaveSheet = false
    @State private var routeNameInput = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AppSpacing.xl) {
                    configSection
                    generateButton

                    if viewModel.isGenerating {
                        generatingIndicator
                    }

                    if let error = viewModel.errorMessage {
                        errorCard(error)
                    }

                    if !viewModel.routeOptions.isEmpty,
                       let coord = viewModel.startCoordinate {
                        routeOptionsSection(startCoord: coord)
                    }
                }
                .padding()
            }
            // The page's ground; without it the sheet drew system black in dark mode.
            .background(Color.surfacePrimary)
            .navigationTitle("Route Genius")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink {
                        SavedRoutesView(viewModel: viewModel)
                    } label: {
                        Label("Saved", systemImage: "bookmark.fill")
                    }
                }
            }
            .sheet(isPresented: $showSaveSheet) {
                saveRouteSheet
                    .strideSheet()
            }
        }
    }

    // MARK: Config section

    private var configSection: some View {
        VStack(spacing: AppSpacing.lg) {
            distanceField
            routeTypePicker
            startPointPicker
        }
        .padding()
        .strideCard(cornerRadius: AppRadius.md)
    }

    private var distanceField: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Label("Distance", systemImage: "ruler")
                .strideEyebrow()
                .foregroundStyle(.textSecondary)

            HStack {
                TextField("e.g. 5", text: $viewModel.distanceInput)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.plain)
                    .font(.dsTitle2)
                    .frame(maxWidth: .infinity)

                Text(viewModel.unitLabel)
                    .font(.dsTitle3)
                    .foregroundStyle(.textSecondary)
            }
            .padding()
            // A well in the card: the page's own ground with a hairline, not the system
            // background (white or black), which broke the one-ground rule.
            .background(.surfacePrimary, in: RoundedRectangle(cornerRadius: AppRadius.md))
            .overlay(RoundedRectangle(cornerRadius: AppRadius.md).strokeBorder(.cardStroke, lineWidth: 1))
        }
    }

    private var routeTypePicker: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Label("Route type", systemImage: "arrow.triangle.2.circlepath")
                .strideEyebrow()
                .foregroundStyle(.textSecondary)

            HStack(spacing: AppSpacing.smPlus) {
                ForEach(RouteType.allCases, id: \.self) { type in
                    RouteTypeButton(
                        type: type,
                        isSelected: viewModel.routeType == type
                    ) {
                        viewModel.routeType = type
                    }
                }
            }
        }
    }

    private var startPointPicker: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Label("Starting point", systemImage: "mappin.and.ellipse")
                .strideEyebrow()
                .foregroundStyle(.textSecondary)

            StrideSegmentedControl(
                selection: $viewModel.startMode,
                options: StartMode.allCases
            ) { Text($0.rawValue) }

            switch viewModel.startMode {
            case .address:
                addressSearchField
            case .currentLocation:
                currentLocationStatus
            }
        }
    }

    // MARK: Address search

    private var addressSearchField: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xsPlus) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.textSecondary)
                    .accessibilityHidden(true)
                TextField("Search address…", text: $viewModel.addressQuery)
                    .autocorrectionDisabled()
                    .onSubmit { Task { await viewModel.searchAddress() } }
                if !viewModel.addressQuery.isEmpty {
                    Button {
                        viewModel.addressQuery = ""
                        viewModel.addressResults = []
                        viewModel.selectedMapItem = nil
                    } label: {
                        StrideIcon(name: .close, size: 14, color: .secondary, strokeWeight: 2.2)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Clear address search")
                }
            }
            .padding(AppSpacing.smPlus)
            .background(.surfacePrimary, in: RoundedRectangle(cornerRadius: AppRadius.sm))
            .overlay(RoundedRectangle(cornerRadius: AppRadius.sm).strokeBorder(.cardStroke, lineWidth: 1))

            if !viewModel.addressResults.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(viewModel.addressResults, id: \.self) { item in
                        Button { viewModel.selectAddress(item) } label: {
                            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                                Text(item.name ?? "Unknown")
                                    .font(.bodyRegular)
                                    .foregroundStyle(.primary)
                                if let title = item.placemark.title {
                                    Text(title)
                                        .font(.dsCaption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, AppSpacing.md)
                            .padding(.vertical, AppSpacing.smPlus)
                        }
                        if item != viewModel.addressResults.last {
                            Divider().padding(.leading, AppSpacing.md)
                        }
                    }
                }
                .background(.surfacePrimary, in: RoundedRectangle(cornerRadius: AppRadius.sm))
                .overlay(RoundedRectangle(cornerRadius: AppRadius.sm).strokeBorder(.cardStroke, lineWidth: 1))
            }

            if let selected = viewModel.selectedMapItem {
                HStack(spacing: AppSpacing.xsPlus) {
                    ZStack {
                        Circle().fill(Color.success).frame(width: 16, height: 16)
                        StrideIcon(name: .check, size: 8, color: .onFill, strokeWeight: 2.5)
                    }
                    Text(selected.name ?? "Selected location")
                        .font(.dsCaption).foregroundStyle(.secondary)
                }
            }
        }
        .onChange(of: viewModel.addressQuery) { _, newValue in
            if newValue.count > 2 { viewModel.searchAddressDebounced() }
        }
    }

    private var currentLocationStatus: some View {
        HStack(spacing: AppSpacing.xsPlus) {
            if viewModel.currentCoordinate != nil {
                ZStack {
                    Circle().fill(Color.success).frame(width: 16, height: 16)
                    StrideIcon(name: .check, size: 8, color: .onFill, strokeWeight: 2.5)
                }
                Text("Location acquired").font(.dsCaption).foregroundStyle(.secondary)
            } else {
                ProgressView().scaleEffect(0.7)
                Text("Acquiring location…").font(.dsCaption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Generate button

    private var generateButton: some View {
        Button {
            Task { await viewModel.generateRouteOptions() }
        } label: {
            Label(
                viewModel.routeOptions.isEmpty ? "Generate routes" : "Regenerate",
                systemImage: viewModel.routeOptions.isEmpty ? "wand.and.stars" : "arrow.clockwise"
            )
        }
        // The shared primary: the route with `onFill` text. It was flat brand with white
        // text (2.8:1) and its own disabled grey.
        .buttonStyle(.strideButton())
        .disabled(!viewModel.canGenerate)
    }

    // MARK: Generating indicator

    private var generatingIndicator: some View {
        HStack(spacing: AppSpacing.md) {
            ProgressView()
            Text("Plotting your route…").font(.bodyRegular).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .strideCard(cornerRadius: AppRadius.md)
    }

    // MARK: Error card

    private func errorCard(_ message: String) -> some View {
        // Status shows in the icon, not a tinted ground: a card like every other one.
        HStack(alignment: .top, spacing: AppSpacing.smPlus) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.dsSubhead)
                .foregroundStyle(.warning)
                .accessibilityHidden(true)
            Text(message).font(.bodyRegular).foregroundStyle(.textSecondary)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .strideCard(cornerRadius: AppRadius.md)
    }

    // MARK: Route options

    @ViewBuilder
    private func routeOptionsSection(startCoord: CLLocationCoordinate2D) -> some View {
        VStack(spacing: AppSpacing.md) {
            Text("CHOOSE A ROUTE")
                .strideEyebrow()
                .foregroundStyle(.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            ForEach(Array(viewModel.routeOptions.enumerated()), id: \.offset) { index, route in
                RouteOptionCard(
                    route: route,
                    startCoord: startCoord,
                    isSelected: viewModel.selectedRouteIndex == index,
                    viewModel: viewModel
                ) {
                    withAnimation(reduceMotion ? nil : AppAnimation.snappy) {
                        viewModel.selectedRouteIndex = index
                    }
                }
            }

            if let route = viewModel.selectedRoute {
                selectedRouteDetail(route: route, startCoord: startCoord)
            }
        }
    }

    // MARK: Selected route detail

    @ViewBuilder
    private func selectedRouteDetail(route: GeneratedRoute, startCoord: CLLocationCoordinate2D) -> some View {
        VStack(spacing: AppSpacing.lg) {
            RouteMapView(
                coordinates: route.coordinates.map(\.clCoordinate),
                startCoordinate: startCoord
            )
            .frame(height: 280)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.md))
            .transition(
                reduceMotion ? AnyTransition.opacity : AnyTransition.opacity.combined(with: .scale(scale: 0.97))
            )

            Button {
                routeNameInput = ""
                showSaveSheet = true
            } label: {
                Label("Save this route", systemImage: "bookmark")
            }
            // Secondary: Generate is the screen's one primary.
            .buttonStyle(.strideButton(.secondary))

            if !route.steps.isEmpty {
                TurnByTurnList(steps: route.steps, viewModel: viewModel)
            }
        }
        .adaptiveAnimation(AppAnimation.gentle, value: viewModel.selectedRouteIndex)
    }

    // MARK: Save route sheet

    private var saveRouteSheet: some View {
        NavigationStack {
            VStack(spacing: AppSpacing.xl) {
                ZStack {
                    // A tile is a tinted circle, never a rounded square. Larger than a
                    // card's 48pt because it leads the sheet, as an empty state's disc does.
                    Circle()
                        .fill(Color.brand.opacity(0.12))
                        .frame(width: 64, height: 64)
                    StrideIcon(name: .flag, size: 28, color: .brand, strokeWeight: 2.0)
                }

                Text("Name your route")
                    .font(.dsTitle2)

                TextField("Route name (optional)", text: $routeNameInput)
                    .strideField()
                    .padding(.horizontal)

                Button {
                    viewModel.saveRoute(name: routeNameInput)
                    showSaveSheet = false
                } label: {
                    Text("Save")
                }
                .buttonStyle(.strideButton())
                .padding(.horizontal)
            }
            .padding(.top, AppSpacing.huge)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { showSaveSheet = false }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - RouteOptionCard

private struct RouteOptionCard: View {
    let route: GeneratedRoute
    let startCoord: CLLocationCoordinate2D
    let isSelected: Bool
    let viewModel: RouteGeniusViewModel
    let onSelect: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: AppSpacing.smPlus) {
                // Header row
                HStack {
                    Text(route.label)
                        .font(.bodyStrong)
                        .foregroundStyle(isSelected ? .brandText : .primary)

                    Spacer()

                    if isSelected {
                        ZStack {
                            Circle().fill(Color.brand).frame(width: 20, height: 20)
                            StrideIcon(name: .check, size: 10, color: .onFill, strokeWeight: 2.5)
                        }
                        .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.scale.combined(with: .opacity))
                    }
                }

                // Mini map thumbnail
                // Thumbnails keep the pin still: the selected route's map below is the
                // screen's one pulse.
                RouteMapView(
                    coordinates: route.coordinates.map(\.clCoordinate),
                    startCoordinate: startCoord,
                    pulses: false
                )
                .frame(height: 120)
                .clipShape(RoundedRectangle(cornerRadius: AppRadius.sm))
                .allowsHitTesting(false)

                // Stats
                HStack(spacing: AppSpacing.lg) {
                    Label(viewModel.formattedDistance(route.distanceMeters), systemImage: "arrow.triangle.swap")
                    Label(viewModel.formattedDuration(route.durationSeconds), systemImage: "clock")
                }
                .font(.dsCaption)
                .foregroundStyle(.secondary)
            }
            .padding(AppSpacing.md)
            // A card with its hairline; the chosen one adds a brand tint and outline.
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: AppRadius.md, style: .continuous)
                        .fill(Color.brand.opacity(0.08))
                }
            }
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: AppRadius.md, style: .continuous)
                        .strokeBorder(Color.brand, lineWidth: 2)
                }
            }
            .strideCard(cornerRadius: AppRadius.md)
            .adaptiveAnimation(AppAnimation.snappy, value: isSelected)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - RouteTypeButton

private struct RouteTypeButton: View {
    let type: RouteType
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: AppSpacing.xsPlus) {
                StrideIcon(name: type.strideIcon, size: 22,
                           color: isSelected ? .onFill : .primary, strokeWeight: 2.0)
                Text(type.localizedName).font(.captionStrong)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, AppSpacing.md)
            // Chosen is the route with `onFill`; the others are wells in the card.
            .background {
                let shape = RoundedRectangle(cornerRadius: AppRadius.md, style: .continuous)
                if isSelected {
                    shape.fill(.route)
                } else {
                    shape.fill(.surfacePrimary)
                        .overlay(shape.strokeBorder(.cardStroke, lineWidth: 1))
                }
            }
            .foregroundStyle(isSelected ? Color.onFill : Color.primary)
            .adaptiveAnimation(AppAnimation.snappy, value: isSelected)
        }
        .buttonStyle(BouncyButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - TurnByTurnList

private struct TurnByTurnList: View {
    let steps: [RouteStep]
    let viewModel: RouteGeniusViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("TURN-BY-TURN")
                .strideEyebrow()
                .foregroundStyle(.secondary)
                .padding(.bottom, AppSpacing.smPlus)

            VStack(spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    TurnByTurnRow(step: step, index: index, viewModel: viewModel)
                    if index < steps.count - 1 {
                        Divider().padding(.leading, 48)
                    }
                }
            }
            .strideCard(cornerRadius: AppRadius.md)
        }
    }
}

// MARK: - TurnByTurnRow

struct TurnByTurnRow: View {
    let step: RouteStep
    let index: Int
    let viewModel: RouteGeniusViewModel

    var body: some View {
        HStack(alignment: .top, spacing: AppSpacing.mdPlus) {
            ZStack {
                Circle()
                    .fill(index == 0 ? Color.brand : Color.secondary.opacity(0.15))
                    .frame(width: 28, height: 28)
                Text("\(index + 1)")
                    .font(.dsCaption.weight(.bold))
                    .foregroundStyle(index == 0 ? Color.onFill : Color.secondary)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(step.instruction).font(.bodyRegular)
                // Apple Maps steps carry no separate street name; only ORS fills it.
                if !step.name.isEmpty {
                    Text(step.name).font(.dsCaption).foregroundStyle(.secondary)
                }
            }

            Spacer()

            Text(viewModel.formattedDistance(step.distanceMeters))
                .font(.dsCaption)
                .foregroundStyle(.textSecondary)
        }
        .padding(.horizontal, AppSpacing.mdPlus)
        .padding(.vertical, AppSpacing.md)
    }
}
