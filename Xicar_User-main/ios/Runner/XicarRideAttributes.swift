//
//  XicarRideAttributes.swift
//  Runner
//
//  Shared ActivityAttributes for Live Activity.
//  This file must also be added to the XicarLiveActivity Widget Extension target
//  when setting it up in Xcode.
//

import Foundation
import ActivityKit

@available(iOS 16.1, *)
struct XicarRideAttributes: ActivityAttributes {
    // Content that changes over time (dynamic)
    public struct ContentState: Codable, Hashable {
        var status: String           // "heading_to_pickup", "arrived_at_pickup", "in_transit", "arriving"
        var statusText: String       // "Driver is on the way"
        var eta: String              // "5 min"
        var driverName: String       // "Juan"
        var vehicleInfo: String      // "Toyota Vios • ABC 1234"
        var progress: Double         // 0.0 to 1.0
    }
    
    // Static attributes (set once, don't change)
    var bookingId: String
    var pickupAddress: String
    var destinationAddress: String
}
