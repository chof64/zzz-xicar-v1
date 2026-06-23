//
//  XicarLiveActivityWidget.swift
//  XicarLiveActivity
//
//  Live Activity widget for XICAR ride tracking.
//  Shows ride status on Lock Screen and Dynamic Island.
//

import ActivityKit
import WidgetKit
import SwiftUI

// MARK: - Main Widget Configuration
struct XicarLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: XicarRideAttributes.self) { context in
            // ═══════════════════════════════════════
            // LOCK SCREEN / BANNER VIEW
            // ═══════════════════════════════════════
            let _ = print("🟢🟢🟢 WIDGET EXTENSION: Lock Screen view is being rendered!")
            let _ = print("🟢 Status: \(context.state.status)")
            let _ = print("🟢 Driver: \(context.state.driverName)")
            let _ = print("🟢 ETA: \(context.state.eta)")
            LockScreenLiveActivityView(
                attributes: context.attributes,
                state: context.state
            )
            .activityBackgroundTint(Color(red: 0.08, green: 0.09, blue: 0.14))
            
        } dynamicIsland: { context in
            // ═══════════════════════════════════════
            // DYNAMIC ISLAND
            // ═══════════════════════════════════════
            DynamicIsland {
                // EXPANDED VIEW
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: "car.fill")
                            .font(.system(size: 18))
                            .foregroundColor(statusColor(context.state.status))
                    }
                    .padding(.leading, 4)
                }
                
                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 4) {
                        Image(systemName: "clock.fill")
                            .font(.system(size: 10))
                            .foregroundColor(.gray)
                        Text(context.state.eta)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                    }
                    .padding(.trailing, 4)
                }
                
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(context.state.statusText)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                        Text(context.state.driverName + " • " + context.state.vehicleInfo)
                            .font(.system(size: 10))
                            .foregroundColor(.gray)
                            .lineLimit(1)
                    }
                }
                
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        // Progress bar
                        RideProgressBar(
                            progress: context.state.progress,
                            status: context.state.status
                        )
                        .frame(height: 20)
                        
                        // Pickup → Destination
                        HStack {
                            HStack(spacing: 3) {
                                Circle()
                                    .fill(Color.green)
                                    .frame(width: 6, height: 6)
                                Text(shortenAddress(context.attributes.pickupAddress))
                                    .font(.system(size: 9))
                                    .foregroundColor(.gray)
                                    .lineLimit(1)
                            }
                            
                            Spacer()
                            
                            Image(systemName: "arrow.right")
                                .font(.system(size: 8))
                                .foregroundColor(.gray.opacity(0.5))
                            
                            Spacer()
                            
                            HStack(spacing: 3) {
                                Text(shortenAddress(context.attributes.destinationAddress))
                                    .font(.system(size: 9))
                                    .foregroundColor(.gray)
                                    .lineLimit(1)
                                Image(systemName: "mappin.circle.fill")
                                    .font(.system(size: 8))
                                    .foregroundColor(.red)
                            }
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.bottom, 4)
                }
                
            } compactLeading: {
                // COMPACT LEADING - Car icon with status color
                Image(systemName: "car.fill")
                    .font(.system(size: 14))
                    .foregroundColor(statusColor(context.state.status))
                    .padding(.leading, 4)
                
            } compactTrailing: {
                // COMPACT TRAILING - ETA
                Text(context.state.eta)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(statusColor(context.state.status))
                    .padding(.trailing, 4)
                
            } minimal: {
                // MINIMAL - Just the car icon
                Image(systemName: "car.fill")
                    .font(.system(size: 12))
                    .foregroundColor(statusColor(context.state.status))
            }
        }
    }
}

// MARK: - Lock Screen View
struct LockScreenLiveActivityView: View {
    let attributes: XicarRideAttributes
    let state: XicarRideAttributes.ContentState
    
    var body: some View {
        VStack(spacing: 12) {
            // Top row: XICAR branding + ETA
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "car.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(Color(red: 0.23, green: 0.51, blue: 0.96))
                    Text("XICAR")
                        .font(.system(size: 16, weight: .heavy))
                        .foregroundColor(.white)
                        .tracking(1.5)
                }
                
                Spacer()
                
                // ETA badge
                HStack(spacing: 4) {
                    Image(systemName: "clock.fill")
                        .font(.system(size: 10))
                    Text(state.eta)
                        .font(.system(size: 14, weight: .bold))
                }
                .foregroundColor(statusColor(state.status))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(statusColor(state.status).opacity(0.15))
                )
            }
            
            // Status text + driver info
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusColor(state.status))
                        .frame(width: 8, height: 8)
                    Text(state.statusText)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                }
                
                Text("\(state.driverName) • \(state.vehicleInfo)")
                    .font(.system(size: 12))
                    .foregroundColor(Color.white.opacity(0.6))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            
            // Progress bar
            RideProgressBar(
                progress: state.progress,
                status: state.status
            )
            .frame(height: 24)
            
            // Bottom: Pickup → Destination
            HStack {
                HStack(spacing: 4) {
                    Image(systemName: "circle.fill")
                        .font(.system(size: 6))
                        .foregroundColor(.green)
                    Text(shortenAddress(attributes.pickupAddress))
                        .font(.system(size: 10))
                        .foregroundColor(Color.white.opacity(0.5))
                        .lineLimit(1)
                }
                
                Spacer()
                
                Image(systemName: "arrow.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(Color.white.opacity(0.3))
                
                Spacer()
                
                HStack(spacing: 4) {
                    Text(shortenAddress(attributes.destinationAddress))
                        .font(.system(size: 10))
                        .foregroundColor(Color.white.opacity(0.5))
                        .lineLimit(1)
                    Image(systemName: "mappin.circle.fill")
                        .font(.system(size: 8))
                        .foregroundColor(.red)
                }
            }
        }
        .padding(16)
    }
}

// MARK: - Progress Bar
struct RideProgressBar: View {
    let progress: Double
    let status: String
    
    var body: some View {
        GeometryReader { geometry in
            let barWidth = geometry.size.width
            let carPosition = barWidth * min(max(progress, 0.05), 0.95)
            
            ZStack(alignment: .leading) {
                // Background track
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.white.opacity(0.15))
                    .frame(height: 4)
                    .offset(y: 0)
                
                // Completed track (gradient)
                RoundedRectangle(cornerRadius: 3)
                    .fill(
                        LinearGradient(
                            colors: [
                                statusColor(status),
                                statusColor(status).opacity(0.7)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: carPosition, height: 4)
                    .offset(y: 0)
                
                // Pickup dot (start)
                Circle()
                    .fill(Color.green)
                    .frame(width: 8, height: 8)
                    .offset(x: -4, y: 0)
                
                // Car icon (at current position)
                Image(systemName: "car.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                    .offset(x: carPosition - 8, y: 0)
                
                // Destination pin (end)
                Image(systemName: "mappin.circle.fill")
                    .font(.system(size: 14))
                    .foregroundColor(.red)
                    .offset(x: barWidth - 12, y: 0)
            }
            .frame(height: 24)
        }
    }
}

// MARK: - Helper Functions
func statusColor(_ status: String) -> Color {
    switch status {
    case "heading_to_pickup":
        return Color(red: 0.23, green: 0.51, blue: 0.96) // Blue
    case "arrived_at_pickup":
        return Color(red: 0.13, green: 0.77, blue: 0.37) // Green
    case "in_transit":
        return Color(red: 0.13, green: 0.77, blue: 0.37) // Green
    case "arriving":
        return Color(red: 0.96, green: 0.62, blue: 0.04) // Amber
    default:
        return Color(red: 0.23, green: 0.51, blue: 0.96) // Blue
    }
}

func shortenAddress(_ address: String) -> String {
    // Take first meaningful part of address
    let parts = address.components(separatedBy: ",")
    let first = parts.first?.trimmingCharacters(in: .whitespaces) ?? address
    if first.count > 20 {
        return String(first.prefix(18)) + "..."
    }
    return first
}

// MARK: - Preview
@available(iOS 16.2, *)
struct XicarLiveActivity_Previews: PreviewProvider {
    static let attributes = XicarRideAttributes(
        bookingId: "test123",
        pickupAddress: "SM City Cebu",
        destinationAddress: "Ayala Center Cebu"
    )
    
    static let contentState = XicarRideAttributes.ContentState(
        status: "heading_to_pickup",
        statusText: "Driver is on the way",
        eta: "5 min",
        driverName: "Juan",
        vehicleInfo: "Toyota Vios • ABC 1234",
        progress: 0.4
    )
    
    static var previews: some View {
        attributes
            .previewContext(contentState, viewKind: .content)
            .previewDisplayName("Lock Screen")
    }
}
