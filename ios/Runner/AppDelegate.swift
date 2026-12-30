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

private enum MetricDescriptor: String, CaseIterable {
  case steps
  case activeEnergy
  case distance

  var identifier: HKQuantityTypeIdentifier {
    switch self {
    case .steps:
      return .stepCount
    case .activeEnergy:
      return .activeEnergyBurned
    case .distance:
      return .distanceWalkingRunning
    }
  }

  var unit: HKUnit {
    switch self {
    case .steps:
      return .count()
    case .activeEnergy:
      return .kilocalorie()
    case .distance:
      return .meter()
    }
  }

  var displayName: String {
    switch self {
    case .steps:
      return "Steps"
    case .activeEnergy:
      return "Active Energy"
    case .distance:
      return "Walking & Running Distance"
    }
  }

  var quantityType: HKQuantityType? {
    HKObjectType.quantityType(forIdentifier: identifier)
  }
}

final class HealthKitStepPlugin: NSObject, FlutterPlugin {
  private static let channelName = "net.intellidwell.step_logger/healthkit"
  private let healthStore = HKHealthStore()

  private var allQuantityTypes: [HKQuantityType] {
    MetricDescriptor.allCases.compactMap { $0.quantityType }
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
    case "getTodayTotals":
      getTodayTotals(result: result)
    case "addSamples":
      addSamples(arguments: call.arguments, result: result)
    case "getRecentAppEntries":
      getRecentAppEntries(arguments: call.arguments, result: result)
    case "deleteEntries":
      deleteEntries(arguments: call.arguments, result: result)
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
    guard HKHealthStore.isHealthDataAvailable(), !allQuantityTypes.isEmpty else {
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

    let typeSet = Set(allQuantityTypes)
    healthStore.requestAuthorization(toShare: typeSet, read: typeSet) { [weak self] success, error in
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

  private func getTodayTotals(result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable() else {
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

    let group = DispatchGroup()
    let stateQueue = DispatchQueue(label: "net.intellidwell.step_logger.totals")
    var totals: [String: Double] = [
      MetricDescriptor.steps.rawValue: 0.0,
      MetricDescriptor.activeEnergy.rawValue: 0.0,
      MetricDescriptor.distance.rawValue: 0.0,
    ]
    var firstError: Error?
    var errorCount = 0

    for descriptor in MetricDescriptor.allCases {
      guard let quantityType = descriptor.quantityType else {
        stateQueue.sync {
          errorCount += 1
        }
        continue
      }

      group.enter()
      let query = HKStatisticsQuery(
        quantityType: quantityType,
        quantitySamplePredicate: predicate,
        options: .cumulativeSum
      ) { _, statistics, error in
        defer { group.leave() }
        stateQueue.sync {
          if let error = error {
            errorCount += 1
            if firstError == nil {
              firstError = error
            }
            return
          }
          let total = statistics?.sumQuantity()?.doubleValue(for: descriptor.unit) ?? 0.0
          totals[descriptor.rawValue] = total
        }
      }

      healthStore.execute(query)
    }

    group.notify(queue: .main) {
      if errorCount == MetricDescriptor.allCases.count, let error = firstError {
        result(
          FlutterError(
            code: "QUERY_ERROR",
            message: error.localizedDescription,
            details: nil
          )
        )
        return
      }
      result(totals)
    }
  }

  private func addSamples(arguments: Any?, result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable() else {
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
      let metricKey = args["metric"] as? String,
      let descriptor = MetricDescriptor(rawValue: metricKey),
      let quantityType = descriptor.quantityType,
      let rawChunks = args["chunks"] as? [[String: Any]],
      !rawChunks.isEmpty
    else {
      reply(
        result,
        FlutterError(
          code: "INVALID_ARGS",
          message: "Expected valid metric and non-empty chunks array.",
          details: nil
        )
      )
      return
    }

    guard healthStore.authorizationStatus(for: quantityType) == .sharingAuthorized else {
      reply(
        result,
        FlutterError(
          code: "NOT_AUTHORIZED",
          message: "Write access to \(descriptor.displayName) is disabled. Enable it in Settings > Health > Data Access & Devices > Step Logger.",
          details: nil
        )
      )
      return
    }

    let wasUserEntered = (args["wasUserEntered"] as? Bool) ?? false
    let attachDevice = (args["attachDevice"] as? Bool) ?? !wasUserEntered
    let device: HKDevice? = attachDevice ? HKDevice.local() : nil
    let metadata: [String: Any]? = wasUserEntered ? [HKMetadataKeyWasUserEntered: true] : nil

    var samples: [HKQuantitySample] = []
    samples.reserveCapacity(rawChunks.count)

    for chunk in rawChunks {
      guard
        let valueNumber = chunk["value"] as? NSNumber,
        let startMillisNumber = chunk["startMillis"] as? NSNumber,
        let endMillisNumber = chunk["endMillis"] as? NSNumber
      else {
        reply(
          result,
          FlutterError(
            code: "INVALID_ARGS",
            message: "Each chunk must include value, startMillis, and endMillis.",
            details: nil
          )
        )
        return
      }

      let value = valueNumber.doubleValue
      let startDate = Date(timeIntervalSince1970: startMillisNumber.doubleValue / 1000.0)
      let endDate = Date(timeIntervalSince1970: endMillisNumber.doubleValue / 1000.0)

      guard value.isFinite, value > 0, startDate < endDate else {
        reply(
          result,
          FlutterError(
            code: "INVALID_ARGS",
            message: "Chunk values must be greater than 0 and start time must be before end time.",
            details: nil
          )
        )
        return
      }

      let quantity = HKQuantity(unit: descriptor.unit, doubleValue: value)
      let sample = HKQuantitySample(
        type: quantityType,
        quantity: quantity,
        start: startDate,
        end: endDate,
        device: device,
        metadata: metadata
      )
      samples.append(sample)
    }

    healthStore.save(samples) { [weak self] success, error in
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
      self.reply(
        result,
        [
          "saved": success,
          "sampleIds": samples.map { $0.uuid.uuidString },
        ]
      )
    }
  }

  private func getRecentAppEntries(arguments: Any?, result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable() else {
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
      limit = 15
    }
    let queryLimit = max(limit * 15, 100)

    let predicate = HKQuery.predicateForObjects(from: HKSource.default())
    let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)

    let group = DispatchGroup()
    let stateQueue = DispatchQueue(label: "net.intellidwell.step_logger.entries")
    var collectedEntries: [[String: Any]] = []
    var firstError: Error?
    var errorCount = 0

    for descriptor in MetricDescriptor.allCases {
      guard let quantityType = descriptor.quantityType else {
        stateQueue.sync {
          errorCount += 1
        }
        continue
      }

      group.enter()
      let query = HKSampleQuery(
        sampleType: quantityType,
        predicate: predicate,
        limit: queryLimit,
        sortDescriptors: [sortDescriptor]
      ) { _, samples, error in
        defer { group.leave() }
        stateQueue.sync {
          if let error = error {
            errorCount += 1
            if firstError == nil {
              firstError = error
            }
            return
          }

          let mapped: [[String: Any]] = (samples as? [HKQuantitySample] ?? []).map { sample in
            [
              "id": sample.uuid.uuidString,
              "metric": descriptor.rawValue,
              "value": sample.quantity.doubleValue(for: descriptor.unit),
              "startMillis": Int64((sample.startDate.timeIntervalSince1970 * 1000.0).rounded()),
              "endMillis": Int64((sample.endDate.timeIntervalSince1970 * 1000.0).rounded()),
              "wasUserEntered": (sample.metadata?[HKMetadataKeyWasUserEntered] as? Bool) == true,
              "hasDevice": sample.device != nil,
            ]
          }
          collectedEntries.append(contentsOf: mapped)
        }
      }

      healthStore.execute(query)
    }

    group.notify(queue: .main) {
      if errorCount == MetricDescriptor.allCases.count, let error = firstError {
        result(
          FlutterError(
            code: "QUERY_ERROR",
            message: error.localizedDescription,
            details: nil
          )
        )
        return
      }

      collectedEntries.sort { lhs, rhs in
        let lEnd = (lhs["endMillis"] as? Int64) ?? 0
        let rEnd = (rhs["endMillis"] as? Int64) ?? 0
        return lEnd > rEnd
      }
      result(collectedEntries)
    }
  }

  private func deleteEntries(arguments: Any?, result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable() else {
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
      let metricKey = args["metric"] as? String,
      let descriptor = MetricDescriptor(rawValue: metricKey),
      let quantityType = descriptor.quantityType,
      let rawIds = args["sampleIds"] as? [String]
    else {
      reply(
        result,
        FlutterError(
          code: "INVALID_ARGS",
          message: "Expected valid metric and sampleIds string array.",
          details: nil
        )
      )
      return
    }

    let uuids = rawIds.compactMap { UUID(uuidString: $0) }
    guard !uuids.isEmpty else {
      reply(
        result,
        FlutterError(
          code: "INVALID_ARGS",
          message: "Expected at least one valid UUID string in sampleIds.",
          details: nil
        )
      )
      return
    }

    let predicate = HKQuery.predicateForObjects(with: Set(uuids))
    let query = HKSampleQuery(
      sampleType: quantityType,
      predicate: predicate,
      limit: HKObjectQueryNoLimit,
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

      guard let samples = samples, !samples.isEmpty else {
        self.reply(result, false)
        return
      }

      self.healthStore.delete(samples) { success, deleteError in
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
