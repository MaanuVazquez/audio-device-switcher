import CoreAudio
import Foundation

let CONFIG_PATH: String = {
    let executablePath = Bundle.main.executablePath ?? CommandLine.arguments[0]
    let binaryDir = URL(fileURLWithPath: executablePath).resolvingSymlinksInPath().deletingLastPathComponent()
    return binaryDir.appendingPathComponent("config.json").path
}()

struct Config: Codable {
    let input: String
    let output: String
}

func log(_ message: String) {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
    let line = "[\(formatter.string(from: Date()))] \(message)\n"
    FileHandle.standardOutput.write(Data(line.utf8))
}

func notify(subtitle: String, message: String) {
    let script = "display notification \"\(message)\" with title \"Audio Defaults\" subtitle \"\(subtitle)\""
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    task.arguments = ["-e", script]
    try? task.run()
}

func getAllDevices() -> [AudioDeviceID] {
    var addr = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDevices,
        mScope:    kAudioObjectPropertyScopeGlobal,
        mElement:  kAudioObjectPropertyElementMain
    )
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else { return [] }
    var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return [] }
    return ids
}

func getName(_ deviceID: AudioDeviceID) -> String? {
    var addr = AudioObjectPropertyAddress(
        mSelector: kAudioObjectPropertyName,
        mScope:    kAudioObjectPropertyScopeGlobal,
        mElement:  kAudioObjectPropertyElementMain
    )
    var name: Unmanaged<CFString>? = nil
    var size = UInt32(MemoryLayout<Unmanaged<CFString>>.size)
    guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &name) == noErr else { return nil }
    return name?.takeRetainedValue() as String?
}

func hasChannels(_ deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Bool {
    var addr = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyStreamConfiguration,
        mScope:    scope,
        mElement:  kAudioObjectPropertyElementMain
    )
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(deviceID, &addr, 0, nil, &size) == noErr, size > 0 else { return false }
    let buf = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
    defer { buf.deallocate() }
    guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, buf) == noErr else { return false }
    return buf.load(as: AudioBufferList.self).mNumberBuffers > 0
}

func listDevices(input: Bool) -> [String] {
    let scope: AudioObjectPropertyScope = input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput
    return getAllDevices().compactMap { id -> String? in
        guard hasChannels(id, scope: scope), let name = getName(id) else { return nil }
        return name
    }
}

func findDevice(named name: String, input: Bool) -> AudioDeviceID? {
    let scope: AudioObjectPropertyScope = input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput
    return getAllDevices().first { getName($0) == name && hasChannels($0, scope: scope) }
}

func setDefault(_ deviceID: AudioDeviceID, input: Bool) -> Bool {
    let sel = input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice
    var addr = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var id = deviceID
    return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &id) == noErr
}

// Set volume to max on whichever elements expose a settable scalar volume
// (master/element-0 on most output devices, per-channel on others).
func setVolumeMax(_ deviceID: AudioDeviceID, input: Bool) {
    let scope: AudioObjectPropertyScope = input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput
    var volume: Float32 = 1.0
    var didSet = false

    for element in UInt32(0)...UInt32(8) {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope:    scope,
            mElement:  element
        )
        guard AudioObjectHasProperty(deviceID, &addr) else { continue }
        var settable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(deviceID, &addr, &settable) == noErr, settable.boolValue else { continue }
        if AudioObjectSetPropertyData(deviceID, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &volume) == noErr {
            didSet = true
        }
    }

    if !didSet {
        log("Note: no settable \(input ? "input" : "output") volume on this device")
    }
}

func loadConfig() -> Config? {
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: CONFIG_PATH)) else {
        log("Error: could not read config at \(CONFIG_PATH)")
        return nil
    }
    guard let config = try? JSONDecoder().decode(Config.self, from: data) else {
        log("Error: could not parse config at \(CONFIG_PATH)")
        return nil
    }
    return config
}

func apply(name: String, input: Bool) {
    guard let id = findDevice(named: name, input: input) else { return }
    let kind = input ? "Input" : "Output"
    if setDefault(id, input: input) {
        log("\(kind) set to: \(name)")
        notify(subtitle: kind, message: "Set to \(name)")
    }
    setVolumeMax(id, input: input)
}

var previousInputs: Set<String> = []
var previousOutputs: Set<String> = []

// On startup `initial` is true and we treat everything currently connected as
// "newly added", so we apply defaults for already-present configured devices.
// On listener callbacks we only apply when a configured device just appeared.
func handleChange(config: Config, initial: Bool) {
    let currentInputs = Set(listDevices(input: true))
    let currentOutputs = Set(listDevices(input: false))

    let addedInputs  = initial ? currentInputs  : currentInputs.subtracting(previousInputs)
    let addedOutputs = initial ? currentOutputs : currentOutputs.subtracting(previousOutputs)

    if addedInputs.contains(config.input) {
        apply(name: config.input, input: true)
    }
    if addedOutputs.contains(config.output) {
        apply(name: config.output, input: false)
    }

    previousInputs = currentInputs
    previousOutputs = currentOutputs
}

let args = CommandLine.arguments
if args.count > 1 {
    switch args[1] {
    case "--list-inputs":
        listDevices(input: true).forEach { print($0) }
        exit(0)
    case "--list-outputs":
        listDevices(input: false).forEach { print($0) }
        exit(0)
    default:
        FileHandle.standardError.write(Data("Unknown argument: \(args[1])\n".utf8))
        exit(1)
    }
}

guard let config = loadConfig() else { exit(1) }

log("Started — watching for '\(config.input)' (input) and '\(config.output)' (output)")
handleChange(config: config, initial: true)

var listenerAddr = AudioObjectPropertyAddress(
    mSelector: kAudioHardwarePropertyDevices,
    mScope:    kAudioObjectPropertyScopeGlobal,
    mElement:  kAudioObjectPropertyElementMain
)

AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &listenerAddr, DispatchQueue.main) { _, _ in
    if let config = loadConfig() {
        handleChange(config: config, initial: false)
    }
}

RunLoop.main.run()
