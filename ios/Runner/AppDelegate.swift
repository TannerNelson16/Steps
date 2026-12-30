import Flutter
import HealthKit
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HealthKitStepPlugin") {
      HealthKitStepPlugin.register(with: registrar)
    }
  }
}

final class HealthKitStepPlugin: NSObject, FlutterPlugin {
  private static let channelName = "net.intellidwell.step_logger/healthkit"
  private let healthStore = HKHealthStore()

  private var stepType: HKQuantityType? {
    HKObjectType.quantityType(forIdentifier: .stepCount)
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: registrar.messenger())
    let instance = HealthKitStepPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isHealthDataAvailable":
      result(HKHealthStore.isHealthDataAvailable())
    case "requestAuthorization":
      requestAuthorization(result: result)
    case "getTodaySteps":
      getTodaySteps(result: result)
    case "addSteps":
      addSteps(arguments: call.arguments, result: result)
    case "getRecentAppEntries":
      getRecentAppEntries(arguments: call.arguments, result: result)
    case "deleteEntry":
      deleteEntry(arguments: call.arguments, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func reply(_ result: @escaping FlutterResult, _ value: Any?) {
    DispatchQueue.main.async {
      result(value)
    }
  }

  private func requestAuthorization(result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable(), let stepType = stepType else {
      reply(
        result,
        FlutterError(
          code: "UNAVAILABLE",
          message: "Apple Health is not available on this device.",
          details: nil
        )
      )
      return
    }

    healthStore.requestAuthorization(toShare: [stepType], read: [stepType]) { [weak self] success, error in
      guard let self = self else { return }
      if let error = error {
        self.reply(
          result,
          FlutterError(
            code: "AUTH_ERROR",
            message: error.localizedDescription,
            details: nil
          )
        )
        return
      }
      self.reply(result, success)
    }
  }

  private func getTodaySteps(result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable(), let stepType = stepType else {
      reply(
        result,
        FlutterError(
          code: "UNAVAILABLE",
          message: "Apple Health is not available on this device.",
          details: nil
        )
      )
      return
    }

    let now = Date()
    let startOfDay = Calendar.current.startOfDay(for: now)
    let predicate = HKQuery.predicateForSamples(withStart: startOfDay, end: now, options: .strictStartDate)

    let query = HKStatisticsQuery(
      quantityType: stepType,
      quantitySamplePredicate: predicate,
      options: .cumulativeSum
    ) { [weak self] _, statistics, error in
      guard let self = self else { return }
      if let error = error {
        self.reply(
          result,
          FlutterError(
            code: "QUERY_ERROR",
            message: error.localizedDescription,
            details: nil
          )
        )
        return
      }
      let total = statistics?.sumQuantity()?.doubleValue(for: .count()) ?? 0
      self.reply(result, Int(total.rounded()))
    }

    healthStore.execute(query)
  }

  private func addSteps(arguments: Any?, result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable(), let stepType = stepType else {
      reply(
        result,
        FlutterError(
          code: "UNAVAILABLE",
          message: "Apple Health is not available on this device.",
          details: nil
        )
      )
      return
    }

    guard
      let args = arguments as? [String: Any],
      let stepsNumber = args["steps"] as? NSNumber,
      let startMillisNumber = args["startMillis"] as? NSNumber,
      let endMillisNumber = args["endMillis"] as? NSNumber
    else {
      reply(
        result,
        FlutterError(
          code: "INVALID_ARGS",
          message: "Expected steps, startMillis, and endMillis.",
          details: nil
        )
      )
      return
    }

    let steps = stepsNumber.intValue
    let startDate = Date(timeIntervalSince1970: startMillisNumber.doubleValue / 1000.0)
    let endDate = Date(timeIntervalSince1970: endMillisNumber.doubleValue / 1000.0)

    guard steps > 0, startDate < endDate else {
      reply(
        result,
        FlutterError(
          code: "INVALID_ARGS",
          message: "Steps must be greater than 0 and start time must be before end time.",
          details: nil
        )
      )
      return
    }

    guard healthStore.authorizationStatus(for: stepType) == .sharingAuthorized else {
      reply(
        result,
        FlutterError(
          code: "NOT_AUTHORIZED",
          message: "Write access to Steps is disabled. Enable it in Settings > Health > Data Access & Devices > Step Logger.",
          details: nil
        )
      )
      return
    }

    let quantity = HKQuantity(unit: .count(), doubleValue: Double(steps))
    let sample = HKQuantitySample(
      type: stepType,
      quantity: quantity,
      start: startDate,
      end: endDate,
      metadata: [HKMetadataKeyWasUserEntered: true]
    )

    healthStore.save(sample) { [weak self] success, error in
      guard let self = self else { return }
      if let error = error {
        self.reply(
          result,
          FlutterError(
            code: "SAVE_ERROR",
            message: error.localizedDescription,
            details: nil
          )
        )
        return
      }
      self.reply(result, ["saved": success, "sampleId": sample.uuid.uuidString])
    }
  }

  private func getRecentAppEntries(arguments: Any?, result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable(), let stepType = stepType else {
      reply(
        result,
        FlutterError(
          code: "UNAVAILABLE",
          message: "Apple Health is not available on this device.",
          details: nil
        )
      )
      return
    }

    let limit: Int
    if let args = arguments as? [String: Any], let limitNumber = args["limit"] as? NSNumber {
      limit = max(1, limitNumber.intValue)
    } else {
      limit = 10
    }

    let predicate = HKQuery.predicateForObjects(from: HKSource.default())
    let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)

    let query = HKSampleQuery(
      sampleType: stepType,
      predicate: predicate,
      limit: limit,
      sortDescriptors: [sortDescriptor]
    ) { [weak self] _, samples, error in
      guard let self = self else { return }
      if let error = error {
        self.reply(
          result,
          FlutterError(
            code: "QUERY_ERROR",
            message: error.localizedDescription,
            details: nil
          )
        )
        return
      }

      let entries: [[String: Any]] = (samples as? [HKQuantitySample] ?? []).map { sample in
        [
          "id": sample.uuid.uuidString,
          "steps": Int(sample.quantity.doubleValue(for: .count()).rounded()),
          "startMillis": Int64((sample.startDate.timeIntervalSince1970 * 1000.0).rounded()),
          "endMillis": Int64((sample.endDate.timeIntervalSince1970 * 1000.0).rounded()),
        ]
      }
      self.reply(result, entries)
    }

    healthStore.execute(query)
  }

  private func deleteEntry(arguments: Any?, result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable(), let stepType = stepType else {
      reply(
        result,
        FlutterError(
          code: "UNAVAILABLE",
          message: "Apple Health is not available on this device.",
          details: nil
        )
      )
      return
    }

    guard
      let args = arguments as? [String: Any],
      let sampleId = args["sampleId"] as? String,
      let uuid = UUID(uuidString: sampleId)
    else {
      reply(
        result,
        FlutterError(
          code: "INVALID_ARGS",
          message: "Expected a valid sampleId UUID string.",
          details: nil
        )
      )
      return
    }

    let predicate = HKQuery.predicateForObject(with: uuid)
    let query = HKSampleQuery(
      sampleType: stepType,
      predicate: predicate,
      limit: 1,
      sortDescriptors: nil
    ) { [weak self] _, samples, error in
      guard let self = self else { return }
      if let error = error {
        self.reply(
          result,
          FlutterError(
            code: "QUERY_ERROR",
            message: error.localizedDescription,
            details: nil
          )
        )
        return
      }

      guard let sample = samples?.first else {
        self.reply(result, false)
        return
      }

      self.healthStore.delete(sample) { success, deleteError in
        if let deleteError = deleteError {
          self.reply(
            result,
            FlutterError(
              code: "DELETE_ERROR",
              message: deleteError.localizedDescription,
              details: nil
            )
          )
          return
        }
        self.reply(result, success)
      }
    }

    healthStore.execute(query)
  }
}
