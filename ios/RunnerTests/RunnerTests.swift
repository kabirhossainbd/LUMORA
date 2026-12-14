import Flutter
import UIKit
import XCTest
@testable import Runner

class RunnerTests: XCTestCase {

  func testEngineVersionAndCubeLutBridge() {
    let version = LumoraEngineBridge.engineVersion()
    XCTAssertFalse(version.isEmpty)
    XCTAssertNotEqual(version, "unknown")

    let cube = """
    LUT_3D_SIZE 2
    0.0 0.0 0.0
    1.0 0.0 0.0
    0.0 1.0 0.0
    1.0 1.0 0.0
    0.0 0.0 1.0
    1.0 0.0 1.0
    0.0 1.0 1.0
    1.0 1.0 1.0
    """
    let parsed = LumoraEngineBridge.parseCubeLutRgba8(cube)
    XCTAssertNotNil(parsed)
    XCTAssertEqual(parsed?["size"] as? Int, 2)
    XCTAssertEqual((parsed?["data"] as? Data)?.count, 2 * 2 * 2 * 4)
  }

  func testCapabilityProbeDoesNotCrash() {
    let cameras = CapabilityProbe.probeAllCameras()
    XCTAssertNotNil(cameras)
  }
}
