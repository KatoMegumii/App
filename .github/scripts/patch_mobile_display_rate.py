#!/usr/bin/env python3
"""
Injects native Variable Refresh Rate (VRR / 120Hz high-refresh + low-Hz reading power save)
support into generated Android (MainActivity.kt) and iOS (Info.plist + AppDelegate.swift)
Flutter runner projects.
"""
import pathlib
import plistlib
import sys

ANDROID_MAIN_ACTIVITY = """package com.katomegumii.qingread

import android.os.Build
import android.view.Display
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.katomegumii.qingread/display_rate"
    }

    private fun getActiveDisplay(): Display? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            display
        } else {
            @Suppress("DEPRECATION")
            windowManager.defaultDisplay
        }
    }

    private fun getSameResModes(): List<Display.Mode> {
        val d = getActiveDisplay() ?: return emptyList()
        val current = d.mode
        return d.supportedModes
            .filter {
                it.physicalWidth == current.physicalWidth &&
                    it.physicalHeight == current.physicalHeight &&
                    it.refreshRate >= 23.5f
            }
            .sortedBy { it.refreshRate }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getCapabilities" -> {
                        try {
                            val modes = getSameResModes()
                            val rates = modes
                                .map { it.refreshRate.roundToInt().toDouble() }
                                .distinct()
                                .sorted()
                            val maxHz = modes.maxOfOrNull { it.refreshRate.toDouble() } ?: 60.0
                            val lowHz = modes.minOfOrNull { it.refreshRate.toDouble() } ?: 60.0
                            result.success(
                                mapOf(
                                    "supported" to (modes.size > 1 || maxHz > 60.5),
                                    "maxHz" to maxHz,
                                    "lowHz" to lowHz,
                                    "rates" to rates
                                )
                            )
                        } catch (e: Exception) {
                            result.success(
                                mapOf(
                                    "supported" to false,
                                    "maxHz" to 60.0,
                                    "lowHz" to 60.0,
                                    "rates" to listOf(60.0)
                                )
                            )
                        }
                    }

                    "setRefreshMode" -> {
                        val modeArg = call.argument<String>("mode") ?: "system"
                        runOnUiThread {
                            try {
                                val lp = window.attributes
                                val modes = getSameResModes()
                                when (modeArg) {
                                    "high" -> {
                                        val best = modes.maxByOrNull { it.refreshRate }
                                        if (best != null) {
                                            lp.preferredDisplayModeId = best.modeId
                                            lp.preferredRefreshRate = best.refreshRate
                                        }
                                    }
                                    "low" -> {
                                        val lowest = modes.minByOrNull { it.refreshRate }
                                        if (lowest != null) {
                                            lp.preferredDisplayModeId = lowest.modeId
                                            lp.preferredRefreshRate = lowest.refreshRate
                                        }
                                    }
                                    else -> {
                                        lp.preferredDisplayModeId = 0
                                        lp.preferredRefreshRate = 0f
                                    }
                                }
                                window.attributes = lp
                                result.success(true)
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }
}
"""

IOS_APP_DELEGATE = """import Flutter
import UIKit
import QuartzCore

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var displayLink: CADisplayLink?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: "com.katomegumii.qingread/display_rate",
        binaryMessenger: controller.binaryMessenger
      )
      channel.setMethodCallHandler { [weak self] call, result in
        let maxFps = Double(UIScreen.main.maximumFramesPerSecond)
        switch call.method {
        case "getCapabilities":
          let supported = maxFps > 60.0
          let lowHz = supported ? 30.0 : 60.0
          let rates = supported ? [30.0, 60.0, maxFps] : [60.0]
          result([
            "supported": supported,
            "maxHz": maxFps,
            "lowHz": lowHz,
            "rates": rates
          ])
        case "setRefreshMode":
          let args = call.arguments as? [String: Any]
          let mode = args?["mode"] as? String ?? "system"
          self?.applyRefreshHint(mode: mode, maxFps: Float(maxFps))
          result(true)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func applyRefreshHint(mode: String, maxFps: Float) {
    if #available(iOS 15.0, *) {
      if mode == "system" {
        displayLink?.invalidate()
        displayLink = nil
        return
      }
      if displayLink == nil {
        let link = CADisplayLink(target: self, selector: #selector(onTick))
        link.add(to: .main, forMode: .common)
        displayLink = link
      }
      if mode == "high" {
        displayLink?.preferredFrameRateRange = CAFrameRateRange(
          minimum: min(60, maxFps),
          maximum: maxFps,
          preferred: maxFps
        )
      } else {
        displayLink?.preferredFrameRateRange = CAFrameRateRange(
          minimum: 10,
          maximum: 60,
          preferred: 30
        )
      }
    }
  }

  @objc private func onTick() {
    // Lightweight ProMotion frame rate hint keeper
  }
}
"""


def patch_android(build_dir: pathlib.Path) -> None:
    kt_files = list(build_dir.glob("android/app/src/main/kotlin/**/MainActivity.kt"))
    if not kt_files:
        target = build_dir / "android/app/src/main/kotlin/com/katomegumii/qingread/MainActivity.kt"
        target.parent.mkdir(parents=True, exist_ok=True)
    else:
        target = kt_files[0]
    target.write_text(ANDROID_MAIN_ACTIVITY, encoding="utf-8")
    print(f"[VRR] Patched Android MainActivity: {target}")


def patch_ios(build_dir: pathlib.Path) -> None:
    plist_path = build_dir / "ios/Runner/Info.plist"
    if plist_path.exists():
        with plist_path.open("rb") as f:
            data = plistlib.load(f)
        # Unlock 120Hz ProMotion for Flutter on iPhone Pro models
        data["CADisableMinimumFrameRateOnPhone"] = True
        with plist_path.open("wb") as f:
            plistlib.dump(data, f)
        print(f"[VRR] Enabled CADisableMinimumFrameRateOnPhone in {plist_path}")

    delegate_path = build_dir / "ios/Runner/AppDelegate.swift"
    if delegate_path.exists():
        delegate_path.write_text(IOS_APP_DELEGATE, encoding="utf-8")
        print(f"[VRR] Patched iOS AppDelegate: {delegate_path}")


if __name__ == "__main__":
    if len(sys.argv) < 3:
        print("Usage: patch_mobile_display_rate.py <android|ios> <build_dir>")
        sys.exit(1)
    platform = sys.argv[1].lower()
    bdir = pathlib.Path(sys.argv[2])
    if platform == "android":
        patch_android(bdir)
    elif platform == "ios":
        patch_ios(bdir)
    else:
        raise SystemExit(f"Unsupported platform: {platform}")
