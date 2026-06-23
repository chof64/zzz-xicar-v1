import Flutter
import UIKit
import FirebaseCore
import FirebaseMessaging
import GoogleMaps
import ActivityKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  // Store the current Live Activity reference
  private var currentActivityId: String?
  
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Initialize Google Maps with API key
    GMSServices.provideAPIKey("AIzaSyClYJ51PzDwEL-A6RFNyyGlYFzLRGtlc_A")
      
    // Firebase is configured in main.dart via firebase_options.dart
    // Do NOT call FirebaseApp.configure() here to avoid double initialization
    
    // Register for remote notifications
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self
      let authOptions: UNAuthorizationOptions = [.alert, .badge, .sound]
      UNUserNotificationCenter.current().requestAuthorization(
        options: authOptions,
        completionHandler: { _, _ in }
      )
    } else {
      let settings: UIUserNotificationSettings =
        UIUserNotificationSettings(types: [.alert, .badge, .sound], categories: nil)
      application.registerUserNotificationSettings(settings)
    }
    
    application.registerForRemoteNotifications()
    
    // Set FCM messaging delegate
    Messaging.messaging().delegate = self
    
    // Register plugins FIRST so rootViewController is fully set up
    GeneratedPluginRegistrant.register(with: self)
    
    // Set up Live Activity method channel AFTER plugin registration
    if let controller = window?.rootViewController as? FlutterViewController {
      let liveActivityChannel = FlutterMethodChannel(
        name: "com.ajmcorp.xicar/live_activity",
        binaryMessenger: controller.binaryMessenger
      )
      
      liveActivityChannel.setMethodCallHandler { [weak self] (call, result) in
        self?.handleLiveActivityCall(call: call, result: result)
      }
    }
    
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
  
  // Handle FCM token
  override func application(_ application: UIApplication, 
                            didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
    Messaging.messaging().apnsToken = deviceToken
  }
  
  // MARK: - Live Activity Handler
  private func handleLiveActivityCall(call: FlutterMethodCall, result: @escaping FlutterResult) {
    if #available(iOS 16.2, *) {
      switch call.method {
      case "startLiveActivity":
        guard let args = call.arguments as? [String: Any] else {
          result(FlutterError(code: "INVALID_ARGS", message: "Invalid arguments", details: nil))
          return
        }
        startLiveActivity(args: args, result: result)
        
      case "updateLiveActivity":
        guard let args = call.arguments as? [String: Any] else {
          result(FlutterError(code: "INVALID_ARGS", message: "Invalid arguments", details: nil))
          return
        }
        updateLiveActivity(args: args, result: result)
        
      case "endLiveActivity":
        endLiveActivity(result: result)
        
      case "isLiveActivitySupported":
        let authInfo = ActivityAuthorizationInfo()
        let enabled = authInfo.areActivitiesEnabled
        print("🔵 isLiveActivitySupported check: \(enabled)")
        print("🔵 iOS version: \(UIDevice.current.systemVersion)")
        result(enabled)
        
      default:
        result(FlutterMethodNotImplemented)
      }
    } else {
      if call.method == "isLiveActivitySupported" {
        result(false)
      } else {
        result(FlutterError(code: "UNSUPPORTED", message: "Live Activities require iOS 16.1+", details: nil))
      }
    }
  }
  
  @available(iOS 16.2, *)
  private func startLiveActivity(args: [String: Any], result: @escaping FlutterResult) {
    print("🔵🔵🔵 START LIVE ACTIVITY CALLED")
    print("🔵 iOS version: \(UIDevice.current.systemVersion)")
    print("🔵 Activities enabled: \(ActivityAuthorizationInfo().areActivitiesEnabled)")
    
    let bookingId = args["bookingId"] as? String ?? ""
    let pickupAddress = args["pickupAddress"] as? String ?? ""
    let destinationAddress = args["destinationAddress"] as? String ?? ""
    let status = args["status"] as? String ?? "heading_to_pickup"
    let statusText = args["statusText"] as? String ?? "Looking for driver..."
    let eta = args["eta"] as? String ?? "Calculating..."
    let driverName = args["driverName"] as? String ?? ""
    let vehicleInfo = args["vehicleInfo"] as? String ?? ""
    let progress = args["progress"] as? Double ?? 0.0
    
    let attributes = XicarRideAttributes(
      bookingId: bookingId,
      pickupAddress: pickupAddress,
      destinationAddress: destinationAddress
    )
    
    let contentState = XicarRideAttributes.ContentState(
      status: status,
      statusText: statusText,
      eta: eta,
      driverName: driverName,
      vehicleInfo: vehicleInfo,
      progress: progress
    )
    
    // Use a single Task to ensure proper sequencing:
    // 1. End all existing activities and WAIT for them to finish
    // 2. Small delay to let the system clean up
    // 3. Then create the new activity
    Task {
      // Step 1: End all existing activities
      let existingCount = Activity<XicarRideAttributes>.activities.count
      print("🔵 Existing activities count: \(existingCount)")
      for activity in Activity<XicarRideAttributes>.activities {
        print("🔵 Ending existing activity: \(activity.id), state: \(activity.activityState)")
        await activity.end(nil, dismissalPolicy: .immediate)
      }
      
      // Step 2: Wait for system to process the cleanup
      if existingCount > 0 {
        print("🔵 Waiting for cleanup...")
        try? await Task.sleep(nanoseconds: 500_000_000) // 0.5 second
      }
      
      // Step 3: Create new activity
      do {
        print("🔵 Requesting Live Activity with bookingId=\(bookingId)")
        print("🔵 Content state: status=\(status), eta=\(eta), progress=\(progress)")
        let activity = try Activity<XicarRideAttributes>.request(
          attributes: attributes,
          contentState: contentState,
          pushType: nil
        )
        self.currentActivityId = activity.id
        print("✅✅✅ Live Activity started successfully!")
        print("✅ Activity ID: \(activity.id)")
        print("✅ Activity state: \(activity.activityState)")
        
        let allActivities = Activity<XicarRideAttributes>.activities
        print("✅ Total active activities now: \(allActivities.count)")
        for act in allActivities {
          print("  📌 Activity \(act.id) - state: \(act.activityState)")
        }
        
        result(activity.id)
      } catch {
        print("❌❌❌ Error starting Live Activity: \(error)")
        print("❌ Error type: \(type(of: error))")
        print("❌ Error description: \(error.localizedDescription)")
        result(FlutterError(code: "START_FAILED", message: error.localizedDescription, details: "\(error)"))
      }
    }
  }
  
  @available(iOS 16.2, *)
  private func updateLiveActivity(args: [String: Any], result: @escaping FlutterResult) {
    let status = args["status"] as? String ?? "heading_to_pickup"
    let statusText = args["statusText"] as? String ?? ""
    let eta = args["eta"] as? String ?? "Calculating..."
    let driverName = args["driverName"] as? String ?? ""
    let vehicleInfo = args["vehicleInfo"] as? String ?? ""
    let progress = args["progress"] as? Double ?? 0.0
    
    let contentState = XicarRideAttributes.ContentState(
      status: status,
      statusText: statusText,
      eta: eta,
      driverName: driverName,
      vehicleInfo: vehicleInfo,
      progress: progress
    )
    
    Task {
      for activity in Activity<XicarRideAttributes>.activities {
        await activity.update(using: contentState)
      }
      print("✅ Live Activity updated: status=\(status), eta=\(eta), progress=\(progress)")
      result(true)
    }
  }
  
  @available(iOS 16.2, *)
  private func endLiveActivity(result: @escaping FlutterResult) {
    Task {
      for activity in Activity<XicarRideAttributes>.activities {
        await activity.end(nil, dismissalPolicy: .immediate)
      }
      currentActivityId = nil
      print("✅ Live Activity ended (immediate dismiss)")
      result(true)
    }
  }
}

// MARK: - MessagingDelegate
extension AppDelegate: MessagingDelegate {
  func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
    print("Firebase FCM token: \(String(describing: fcmToken))")
    let dataDict: [String: String] = ["token": fcmToken ?? ""]
    NotificationCenter.default.post(
      name: Notification.Name("FCMToken"),
      object: nil,
      userInfo: dataDict
    )
  }
}
