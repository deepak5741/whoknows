import Foundation
import CoreAudio
import AudioToolbox
import AVFoundation

// ─────────────────────────────────────────────
// Stream 2: "Others" (Meeting / Browser Audio)
// Captures system audio from browser (Google Meet,
// Teams, etc.) via Core Audio Process Tap.
// Zero microphone audio exists in this pipeline.
//
// Reads the tap's real format (sample rate, channels,
// interleaving) instead of assuming 48 kHz mono, and
// restarts itself when the output device or its sample
// rate changes (e.g. Bluetooth buds switching to call mode).
// ─────────────────────────────────────────────

@available(macOS 14.2, *)
public class SystemStreamCaptureEngine {

    public private(set) var isCapturing = false

    private var tapID: AudioObjectID = 0
    private var aggDeviceID: AudioObjectID = 0
    private var outputDeviceID: AudioObjectID = 0
    private var ioProcID: AudioDeviceIOProcID?

    // Real stream format (filled from the tap at start)
    private var sourceSampleRate: Double = 48000
    private var isFloatFormat = true
    private var tapChannels = 2
    private var tapNonInterleaved = false
    private var lastLevelSent = Date.distantPast

    // VAD / segmentation (adaptive noise floor, live partials)
    private let segmenter = SpeechSegmenter(label: "others", minThreshold: 0.004, silenceToFlush: 0.5)

    // Device-change listeners
    private var listenersInstalled = false
    private var listenerDeviceID: AudioObjectID = 0
    private var restartWorkItem: DispatchWorkItem?
    /// Output device + rate at the last start — notifications that leave them unchanged are ignored
    private var startedOutputRate: Double = 0
    private var startedAt = Date.distantPast
    private let listenerQueue = DispatchQueue(label: "com.whoknows.systemaudio.listeners")
    private var defaultOutputAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    private var sampleRateAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyNominalSampleRate,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    private lazy var changeListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        self?.scheduleRestart()
    }

    // Callbacks
    public var onSystemAudioLevel: ((Float) -> Void)?
    public var onSegment: ((SpeechSegmenter.Segment) -> Void)?
    public var onError: ((_ message: String) -> Void)?

    public init() {
        segmenter.onSegment = { [weak self] seg in self?.onSegment?(seg) }
    }

    // MARK: - Start

    public func start() throws {
        guard !isCapturing else { return }

        // 1. Default output device (used as the aggregate's clock)
        let outputID = try Self.defaultOutputDevice()
        outputDeviceID = outputID
        let deviceUID = try Self.deviceUID(outputID)

        // 2. Process tap on all system audio, not muted
        let tapDesc = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        tapDesc.uuid = UUID()
        tapDesc.muteBehavior = .unmuted
        tapDesc.isPrivate = true

        var tap: AudioObjectID = 0
        let tapErr = AudioHardwareCreateProcessTap(tapDesc, &tap)
        guard tapErr == noErr else {
            throw Self.error(Int(tapErr), "Could not tap system audio. Allow Who Knows in System Settings › Privacy & Security › Screen & System Audio Recording.")
        }
        tapID = tap

        // 3. Read the tap's actual stream format
        var asbd = AudioStreamBasicDescription()
        var asbdSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var fmtAddr = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectGetPropertyData(tap, &fmtAddr, 0, nil, &asbdSize, &asbd) == noErr, asbd.mSampleRate > 0 {
            sourceSampleRate = asbd.mSampleRate
            isFloatFormat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
            tapChannels = max(1, Int(asbd.mChannelsPerFrame))
            tapNonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        } else {
            tapChannels = 2
            tapNonInterleaved = false
            sourceSampleRate = Self.nominalSampleRate(outputID) ?? 48000
            isFloatFormat = true
        }
        print("🔊 System tap format: \(sourceSampleRate) Hz, \(asbd.mChannelsPerFrame) ch, float=\(isFloatFormat), nonInterleaved=\((asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0)")

        // 4. Aggregate device: output device as clock + the tap as input
        let aggDesc: [String: Any] = [
            kAudioAggregateDeviceNameKey as String: "WhoKnowsSystemAudioTap",
            kAudioAggregateDeviceUIDKey as String: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey as String: deviceUID,
            kAudioAggregateDeviceIsPrivateKey as String: true,
            kAudioAggregateDeviceIsStackedKey as String: false,
            kAudioAggregateDeviceTapAutoStartKey as String: true,
            kAudioAggregateDeviceSubDeviceListKey as String: [
                [kAudioSubDeviceUIDKey as String: deviceUID]
            ],
            kAudioAggregateDeviceTapListKey as String: [
                [
                    kAudioSubTapDriftCompensationKey as String: true,
                    kAudioSubTapUIDKey as String: tapDesc.uuid.uuidString
                ]
            ]
        ]

        var aggDev: AudioObjectID = 0
        let aggErr = AudioHardwareCreateAggregateDevice(aggDesc as CFDictionary, &aggDev)
        guard aggErr == noErr else {
            teardownCoreAudioObjects()
            throw Self.error(Int(aggErr), "Failed to create aggregate device")
        }
        aggDeviceID = aggDev

        // IO runs at the aggregate's clock — prefer that rate when it differs.
        if let aggRate = Self.nominalSampleRate(aggDev), aggRate != sourceSampleRate {
            print("🔊 Aggregate runs at \(aggRate) Hz (tap said \(sourceSampleRate) Hz) — using \(aggRate).")
            sourceSampleRate = aggRate
        }

        // 5. IOProc to ingest audio frames
        let clientData = Unmanaged.passUnretained(self).toOpaque()
        var proc: AudioDeviceIOProcID?
        let procErr = AudioDeviceCreateIOProcID(aggDev, { _, _, inInputData, _, _, _, inClientData -> OSStatus in
            guard let inClientData else { return noErr }
            let engine = Unmanaged<SystemStreamCaptureEngine>.fromOpaque(inClientData).takeUnretainedValue()
            engine.processIncomingAudio(inputData: inInputData)
            return noErr
        }, clientData, &proc)

        guard procErr == noErr, let pID = proc else {
            teardownCoreAudioObjects()
            throw Self.error(Int(procErr), "Failed to create IOProc")
        }
        ioProcID = pID

        // 6. Start
        segmenter.reset(sourceRate: sourceSampleRate)
        isCapturing = true

        let startErr = AudioDeviceStart(aggDev, pID)
        guard startErr == noErr else {
            isCapturing = false
            teardownCoreAudioObjects()
            throw Self.error(Int(startErr), "Failed to start audio device")
        }

        startedOutputRate = Self.nominalSampleRate(outputDeviceID) ?? 0
        startedAt = Date()
        installListenersIfNeeded()
        print("🔊 SystemStreamCaptureEngine running (Core Audio Process Tap).")
    }

    // MARK: - Audio processing (real-time thread)

    private func processIncomingAudio(inputData: UnsafePointer<AudioBufferList>) {
        guard isCapturing, isFloatFormat else { return }

        let all = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inputData))
        guard all.count > 0 else { return }

        // The aggregate's input = [output device's own inputs (e.g. Bluetooth headset mic
        // in call mode)] + [the tap]. The tap streams always come LAST, so only read those.
        // Mixing in the headset-mic stream is what garbled "Others" during real calls.
        let tapBufferCount = tapNonInterleaved ? min(tapChannels, all.count) : 1
        let tapBuffers = Array(all.suffix(tapBufferCount))

        var mono: [Float]
        if tapBuffers.count == 1 {
            let buf = tapBuffers[0]
            guard let data = buf.mData else { return }
            let channels = max(Int(buf.mNumberChannels), 1)
            let frames = Int(buf.mDataByteSize) / (MemoryLayout<Float>.size * channels)
            guard frames > 0 else { return }
            let ptr = data.bindMemory(to: Float.self, capacity: frames * channels)
            mono = [Float](repeating: 0, count: frames)
            let scale = 1.0 / Float(channels)
            for i in 0..<frames {
                var s: Float = 0
                for c in 0..<channels { s += ptr[i * channels + c] }
                mono[i] = s * scale
            }
        } else {
            let frames = tapBuffers.map { Int($0.mDataByteSize) / MemoryLayout<Float>.size }.min() ?? 0
            guard frames > 0 else { return }
            mono = [Float](repeating: 0, count: frames)
            var used = 0
            for buf in tapBuffers {
                guard let data = buf.mData else { continue }
                let ptr = data.bindMemory(to: Float.self, capacity: frames)
                for i in 0..<frames { mono[i] += ptr[i] }
                used += 1
            }
            guard used > 0 else { return }
            let scale = 1.0 / Float(used)
            for i in 0..<frames { mono[i] *= scale }
        }

        // Level meter
        var sum: Float = 0
        for s in mono { sum += s * s }
        let rms = sqrt(sum / Float(mono.count))
        let now = Date()
        if now.timeIntervalSince(lastLevelSent) >= 0.05 {     // ~20 Hz meter
            lastLevelSent = now
            let normalizedLevel = min(max(rms * 5.0, 0.0), 1.0)
            DispatchQueue.main.async { [weak self] in
                self?.onSystemAudioLevel?(normalizedLevel)
            }
        }

        segmenter.feed(mono)
        if let dir = Self.dumpDir { Self.debugAppend(mono, rate: sourceSampleRate, dir: dir) }
    }

    // Dev only: WK_DUMP_AUDIO=/dir writes the raw "Others" stream to others-raw.f32 (+ rate in name)
    private static let dumpDir = ProcessInfo.processInfo.environment["WK_DUMP_AUDIO"]
    private static var dumpHandle: FileHandle?
    private static func debugAppend(_ mono: [Float], rate: Double, dir: String) {
        if dumpHandle == nil {
            let path = "\(dir)/others-\(Int(rate)).f32"
            FileManager.default.createFile(atPath: path, contents: nil)
            dumpHandle = FileHandle(forWritingAtPath: path)
        }
        mono.withUnsafeBufferPointer { dumpHandle?.write(Data(buffer: $0)) }
    }

    // MARK: - Stop

    public func stop() {
        guard isCapturing || aggDeviceID != 0 || tapID != 0 else { return }
        isCapturing = false
        segmenter.flush()
        teardownCoreAudioObjects()
        removeListeners()
        DispatchQueue.main.async { [weak self] in self?.onSystemAudioLevel?(0.0) }
        print("🛑 SystemStreamCaptureEngine stopped.")
    }

    private func teardownCoreAudioObjects() {
        if let proc = ioProcID, aggDeviceID != 0 {
            AudioDeviceStop(aggDeviceID, proc)
            AudioDeviceDestroyIOProcID(aggDeviceID, proc)
        }
        ioProcID = nil
        if aggDeviceID != 0 {
            AudioHardwareDestroyAggregateDevice(aggDeviceID)
            aggDeviceID = 0
        }
        if tapID != 0 {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = 0
        }
    }

    // MARK: - Restart when the output device or its rate changes

    private func installListenersIfNeeded() {
        guard !listenersInstalled else { return }
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultOutputAddress, listenerQueue, changeListener)
        listenerDeviceID = outputDeviceID
        AudioObjectAddPropertyListenerBlock(listenerDeviceID, &sampleRateAddress, listenerQueue, changeListener)
        listenersInstalled = true
    }

    private func removeListeners() {
        guard listenersInstalled else { return }
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultOutputAddress, listenerQueue, changeListener)
        AudioObjectRemovePropertyListenerBlock(listenerDeviceID, &sampleRateAddress, listenerQueue, changeListener)
        listenersInstalled = false
    }

    private func scheduleRestart() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.restartWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.isCapturing else { return }
                // Ignore echoes of our own start and changes that didn't change anything
                // (the mic's voice processing pokes the output device too)
                let device = (try? Self.defaultOutputDevice()) ?? self.outputDeviceID
                let rate = Self.nominalSampleRate(device) ?? self.startedOutputRate
                if device == self.outputDeviceID &&
                   (rate == self.startedOutputRate || Date().timeIntervalSince(self.startedAt) < 2) { return }
                print("🔁 Output device or sample rate changed — restarting system audio tap.")
                self.stop()
                do {
                    try self.start()
                } catch {
                    print("⚠️ System audio restart failed: \(error.localizedDescription)")
                    self.onError?(error.localizedDescription)
                }
            }
            self.restartWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
        }
    }

    // MARK: - Core Audio helpers

    private static func defaultOutputDevice() throws -> AudioObjectID {
        var id = AudioObjectID(0)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let err = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        guard err == noErr, id != 0 else { throw error(Int(err), "Failed to get default output device") }
        return id
    }

    private static func deviceUID(_ device: AudioObjectID) throws -> String {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var uid: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let err = AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &uid)
        guard err == noErr, let value = uid?.takeRetainedValue() else {
            throw error(Int(err), "Failed to read output device UID")
        }
        return value as String
    }

    private static func nominalSampleRate(_ device: AudioObjectID) -> Double? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var rate = Float64(0)
        var size = UInt32(MemoryLayout<Float64>.size)
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &rate) == noErr, rate > 0 else { return nil }
        return rate
    }

    private static func error(_ code: Int, _ message: String) -> NSError {
        NSError(domain: "SystemStreamCapture", code: code, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
