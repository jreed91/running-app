import SwiftUI

// MARK: - SavedRoutesView

/// Displays all saved routes with a detail drill-down showing the map and steps.
struct SavedRoutesView: View {

    @State var viewModel: RouteGeniusViewModel
    @State private var routeToDelete: SavedRoute?
    @State private var showDeleteConfirm = false

    var body: some View {
        Group {
            if viewModel.savedRoutes.isEmpty {
                StrideEmptyState(
                    "No saved routes",
                    systemImage: "map",
                    description: Text("Generate and save a route to see it here.")
                )
                .background(Color.surfacePrimary)
            } else {
                List {
                    ForEach(viewModel.savedRoutes) { route in
                        NavigationLink {
                            SavedRouteDetailView(route: route, viewModel: viewModel)
                        } label: {
                            SavedRouteRow(route: route, viewModel: viewModel)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                routeToDelete = route
                                showDeleteConfirm = true
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                    .strideListRow()
                }
                .strideList()
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("Saved routes")
        .navigationBarTitleDisplayMode(.large)
        .onAppear { viewModel.loadSavedRoutes() }
        .confirmationDialog(
            "Delete route?",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let route = routeToDelete {
                    viewModel.deleteRoute(route)
                    routeToDelete = nil
                }
            }
            Button("Cancel", role: .cancel) { routeToDelete = nil }
        } message: {
            Text("This route will be permanently removed.")
        }
    }
}

// MARK: - SavedRouteRow

private struct SavedRouteRow: View {
    let route: SavedRoute
    let viewModel: RouteGeniusViewModel

    var body: some View {
        HStack(spacing: AppSpacing.mdPlus) {
            // Icon
            ZStack {
                Circle()
                    .fill(Color.brand.opacity(0.12))
                    .frame(width: 48, height: 48)
                StrideIcon(name: route.routeType.strideIcon, size: 24, color: .brand, strokeWeight: 2.0)
            }

            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(route.name)
                    .font(.bodyStrong)
                    .lineLimit(1)

                HStack(spacing: AppSpacing.xsPlus) {
                    Text(viewModel.formattedDistance(route.actualDistanceMeters))
                        .font(.dsCaption)
                        .foregroundStyle(.textSecondary)
                    Text("·")
                        .font(.dsCaption)
                        .foregroundStyle(.tertiary)
                    Text(route.routeType.localizedName)
                        .font(.dsCaption)
                        .foregroundStyle(.textSecondary)
                    Text("·")
                        .font(.dsCaption)
                        .foregroundStyle(.tertiary)
                    Text(route.createdAt.formatted(.dateTime.month(.abbreviated).day().year()))
                        .font(.dsCaption)
                        .foregroundStyle(.textSecondary)
                }
            }
        }
        .padding(.vertical, AppSpacing.xs)
    }
}

// MARK: - SavedRouteDetailView

struct SavedRouteDetailView: View {
    let route: SavedRoute
    let viewModel: RouteGeniusViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.xl) {
                // Stats bar
                HStack {
                    DetailStat(
                        label: "Distance",
                        value: viewModel.formattedDistance(route.actualDistanceMeters)
                    )
                    Divider().frame(height: 40)
                    DetailStat(
                        label: "Est. time",
                        value: viewModel.formattedDuration(route.estimatedDurationSeconds)
                    )
                    Divider().frame(height: 40)
                    DetailStat(label: "Type", value: route.routeType.localizedName)
                }
                .padding()
                .strideCard(cornerRadius: AppRadius.md)

                // Map
                SavedRouteMapView(route: route)
                    .frame(height: 300)
                    .clipShape(RoundedRectangle(cornerRadius: AppRadius.md))

                // Turn-by-turn
                if !route.steps.isEmpty {
                    savedRouteTurnByTurn
                }
            }
            .padding()
        }
        .background(Color.surfacePrimary)
        .navigationTitle(route.name)
        // Inline: a runner-typed name can be long, and a large title would wrap it.
        .navigationBarTitleDisplayMode(.inline)
    }

    private var savedRouteTurnByTurn: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("TURN-BY-TURN")
                .strideEyebrow()
                .foregroundStyle(.textSecondary)
                .padding(.bottom, AppSpacing.smPlus)

            VStack(spacing: 0) {
                ForEach(Array(route.steps.enumerated()), id: \.offset) { index, step in
                    TurnByTurnRow(step: step, index: index, viewModel: viewModel)
                    if index < route.steps.count - 1 {
                        Divider().padding(.leading, 48)
                    }
                }
            }
            .strideCard(cornerRadius: AppRadius.md)
        }
    }
}

// MARK: - DetailStat

private struct DetailStat: View {
    let label: String
    let value: String

    var body: some View {
        VStack(spacing: AppSpacing.xs) {
            Text(value)
                .font(.bodyStrong)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(label)
                .font(.dsCaption)
                .foregroundStyle(.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }
}
