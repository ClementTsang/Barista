import SwiftUI

// From https://stackoverflow.com/a/74535684
extension Array: RawRepresentable where Element: Codable {
  public init?(rawValue: String) {
    guard let data = rawValue.data(using: .utf8),
      let result = try? JSONDecoder().decode([Element].self, from: data)
    else {
      return nil
    }
    self = result
  }

  public var rawValue: String {
    guard let data = try? JSONEncoder().encode(self),
      let result = String(data: data, encoding: .utf8)
    else {
      return "[]"
    }
    return result
  }
}

enum CaffeinateState: Equatable {
  case starting(Process)
  case running(Process)
  case stopping(Process)
  case stopped
}

final class CaffeinateController: ObservableObject {
  @Published var isEnabled: Bool {
    didSet {
      if isEnabled {
        start()
      } else {
        stop()
      }
    }
  }

  // Corresponds to -d
  @Published var canDisplaySleep: Bool {
    didSet { settingChanged(key: "canDisplaySleep", value: canDisplaySleep) }
  }

  // Corresponds to -i
  @Published var canSystemIdleSleep: Bool {
    didSet { settingChanged(key: "canSystemIdleSleep", value: canSystemIdleSleep) }
  }

  // Corresponds to -m
  @Published var canDiskIdleSleep: Bool {
    didSet { settingChanged(key: "canDiskIdleSleep", value: canDiskIdleSleep) }
  }

  // Corresponds to -s
  @Published var canSystemSleepOnAC: Bool {
    didSet { settingChanged(key: "canSystemSleepOnAC", value: canSystemSleepOnAC) }
  }

  @Published private(set) var runState = CaffeinateState.stopped

  private var process: Process?

  init() {
    let defaults = UserDefaults.standard
    canDisplaySleep = defaults.bool(forKey: "canDisplaySleep")
    canSystemIdleSleep = defaults.bool(forKey: "canSystemIdleSleep")
    canDiskIdleSleep = defaults.bool(forKey: "canDiskIdleSleep")
    canSystemSleepOnAC = defaults.bool(forKey: "canSystemSleepOnAC")
    isEnabled = defaults.bool(forKey: "enableOnStartup")

    if isEnabled {
      start()
    }
  }

  // Change the setting, and then restart the process if it is currently enabled.
  private func settingChanged(key: String, value: Bool) {
    UserDefaults.standard.set(value, forKey: key)

    if isEnabled {
      stop()
      start()
    }
  }

  private func stop() {
    guard let process else {
      runState = .stopped
      return
    }

    runState = .stopping(process)
    process.terminate()
    process.waitUntilExit()
    self.process = nil
    runState = .stopped
  }

  private func start() {
    guard process == nil else {
      return
    }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    var arguments = ["caffeinate"]

    if canDisplaySleep {
      arguments.append("-d")
    }

    if canSystemIdleSleep {
      arguments.append("-i")
    }

    if canDiskIdleSleep {
      arguments.append("-m")
    }

    if canSystemSleepOnAC {
      arguments.append("-s")
    }

    process.arguments = ["-c", arguments.joined(separator: " ")]
    self.process = process
    runState = .starting(process)

    do {
      try process.run()
      runState = .running(process)
    } catch {
      self.process = nil
      runState = .stopped
      isEnabled = false
    }
  }
}

@main
struct BaristaApp: App {
  @StateObject private var caffeinateController = CaffeinateController()

  var body: some Scene {
    MenuBarExtra {
      BaristaMenu(caffeinateController: caffeinateController)
    } label: {
      BaristaMenuBarIcon(isEnabled: caffeinateController.isEnabled)
    }.menuBarExtraStyle(.window)
  }

  // TODO: Kill caffeinate on app kill
}

private struct BaristaMenuBarIcon: View {
  let isEnabled: Bool

  var body: some View {
    Image(
      nsImage: Self.trayImage(
        named: isEnabled ? "tray-icon-enabled" : "tray-icon",
        opacity: isEnabled ? 1.0 : 0.5
      )
    )
    .accessibilityLabel(isEnabled ? "Barista enabled" : "Barista disabled")
  }

  // MenuBarExtra labels ignore SwiftUI sizing and opacity modifiers, so bake both into the image itself.
  private static func trayImage(named name: String, opacity: CGFloat) -> NSImage {
    let source = NSImage(named: name) ?? NSImage()
    let image = NSImage(size: NSSize(width: 20, height: 20), flipped: false) { rect in
      source.draw(in: rect, from: .zero, operation: .sourceOver, fraction: opacity)
      return true
    }
    image.isTemplate = true
    return image
  }
}

struct MenuToggle: ToggleStyle {
  func makeBody(configuration: Configuration) -> some View {
    return VStack(
      alignment: /*@START_MENU_TOKEN@*/ .center /*@END_MENU_TOKEN@*/,
      content: {
        HStack {
          configuration.label.font(.system(size: 12))
          Spacer()
          Toggle(configuration).toggleStyle(.switch).labelsHidden()
        }
      }
    )
    .padding([.horizontal], 10.0)
  }
}

struct BaristaMenu: View {
  // TODO: Maybe support a list of PIDs/process names to automatically turn on?

  @Environment(\.openURL) private var openURL

  @ObservedObject var caffeinateController: CaffeinateController

  @AppStorage("enableOnStartup")
  var enableOnStartup = false

  //    // Corresponds to -u
  //    @AppStorage("preventSleep")
  //    var preventSleep = false
  //
  //    // Corresponds to -t
  //    @AppStorage("preventSleepSeconds")
  //    var preventSleepSeconds = 5

  //    // Corresponds to -w
  //    @AppStorage("waitForPids")
  //    var waitForPids = false
  //
  //    @AppStorage("pids")
  //    var pids: Array<Int> = []

  //    @AppStorage("disableWhenNotOnAC")
  //    var disableWhenNotOnAC = false

  @State private var quitHovered = false
  @State private var githubHovered = false
  @State private var donateHovered = false

  private static let formatter: NumberFormatter = {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    return formatter
  }()

  let vertical_padding = 10.0

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Toggle("Prevent Display Sleep", isOn: $caffeinateController.canDisplaySleep).toggleStyle(MenuToggle()).padding([.top], vertical_padding)
      Toggle("Prevent Idle Sleep", isOn: $caffeinateController.canSystemIdleSleep).toggleStyle(MenuToggle())
      Toggle("Prevent Disks from Idle Sleep", isOn: $caffeinateController.canDiskIdleSleep).toggleStyle(MenuToggle())
      Toggle("Keep System Awake on AC", isOn: $caffeinateController.canSystemSleepOnAC).toggleStyle(MenuToggle())
      Toggle("Enable on Startup", isOn: $enableOnStartup).toggleStyle(MenuToggle())
      // Toggle("Automatically Wake Computer", isOn: $preventSleep).toggleStyle(MenuToggle())
      // Toggle("Disable When Not on AC", isOn: $disableWhenNotOnAC).toggleStyle(MenuToggle())

      Divider()

      let BaristaToggleDescription =
        if caffeinateController.isEnabled {
          switch caffeinateController.runState {
          case .starting(let process):
            "Barista is starting (PID: \(process.processIdentifier))"
          case .running(let process):
            "Barista is running (PID: \(process.processIdentifier))"
          case .stopping(let process):
            "Barista is stopping (PID: \(process.processIdentifier))"
          case .stopped:
            "Barista is off"
          }
        } else {
          "Barista is off"
        }

      VStack(
        alignment: /*@START_MENU_TOKEN@*/ .center /*@END_MENU_TOKEN@*/,
        content: {
          HStack {
            VStack(alignment: .leading) {
              Text("Enable Barista").font(.system(size: 12)).fontWeight(.semibold)
              Text(BaristaToggleDescription).font(.system(size: 10))
            }
            Spacer()
            Toggle("Enable Barista", isOn: $caffeinateController.isEnabled).toggleStyle(.switch)
              .labelsHidden()
          }
        }
      )
      .padding([.horizontal], 10.0)

      Divider()

      HStack(alignment: .center, spacing: 8.0) {
        Button(action: {
          openURL(URL(string: "https://github.com/ClementTsang/Barista")!)
        }) {
          Text("GitHub")
        }.buttonStyle(.borderless)
          .tint(githubHovered ? .accentColor : .primary)
          .onHover(perform: { hovering in
            githubHovered = hovering
          })

        Divider().frame(height: 14)

        Button(action: {
          openURL(URL(string: "https://ko-fi.com/clementtsang")!)
        }) {
          Text("Donate")
        }.buttonStyle(.borderless)
          .tint(donateHovered ? .accentColor : .primary)
          .onHover(perform: { hovering in
            donateHovered = hovering
          })

        Divider().frame(height: 14)

        Button(action: {
          caffeinateController.isEnabled = false
          NSApplication.shared.terminate(nil)
        }) {
          Text("Quit")
        }
        .buttonStyle(.borderless)
        .tint(quitHovered ? .accentColor : .primary)
        .onHover(perform: { hovering in
          quitHovered = hovering
        })
      }
      .frame(maxWidth: .infinity)
      .padding([.horizontal], 8.0)
      .padding([.bottom], vertical_padding)
    }
  }
}
