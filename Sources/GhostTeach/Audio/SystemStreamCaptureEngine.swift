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

    // VAD & segment accumulation
    private var accumulatedSamples = [Float]()
    private var silenceDuration: Double = 0
    private let silenceToFlush: Double = 0.75      // seconds of quiet that ends an utterance
    private let maxSegmentSeconds: Double = 12     // force a flush during long monologues
    private let speechEnergyThreshold: Float = 0.008

    // Device-change listeners
    private var listenersInstalled = false
    private var listenerDeviceID: AudioObjectID = 0
    private var restartWorkItem: DispatchWorkItem?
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
    public var onSpeechSegment: ((_ samples: [Float], _ timestamp: Date) -> Void)?
    public var onError: ((_ message: String) -> Void)?

    public init() {}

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
        } else {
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
        accumulatedSamples.removeAll()
        silenceDuration = 0
        isCapturing = true

        let startErr = AudioDeviceStart(aggDev, pID)
        guard startErr == noErr else {
            isCapturing = false
            teardownCoreAudioObjects()
            throw Self.error(Int(startErr), "Failed to start audio device")
        }

        installListenersIfNeeded()
        print("🔊 SystemStreamCaptureEngine running (Core Audio Process Tap).")
    }

    // MARK: - Audio processing (real-time thread)

    private func processIncomingAudio(inputData: UnsafePointer<AudioBufferList>) {
        guard isCapturing, isFloatFormat else { return }

        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inputData))
        guard buffers.count > 0 else { return }

        // Downmix to mono: interleaved (1 buffer, N ch) or non-interleaved (N buffers, 1 ch)
        var mono: [Float]
        if buffers.count == 1 {
            let buf = buffers[0]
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
            let frames = buffers.map { Int($0.mDataByteSize) / MemoryLayout<Float>.size }.min() ?? 0
            guard frames > 0 else { return }
            mono = [Float](repeating: 0, count: frames)
            var used = 0
            for buf in buffers {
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
        let normalizedLevel = min(max(rms * 5.0, 0.0), 1.0)
        DispatchQueue.main.async { [weak self] in
            self?.onSystemAudioLevel?(normalizedLevel)
        }

        // Resample to 16 kHz from the real source rate
        let resampled = AudioResampler.resampleTo16k(input: mono, inputSampleRate: sourceSampleRate)
        let chunkSeconds = Double(mono.count) / sourceSampleRate

        // VAD & segmentation
        if rms > speechEnergyThreshold {
            silenceDuration = 0
            accumulatedSamples.append(contentsOf: resampled)
        } else if !accumulatedSamples.isEmpty {
            silenceDuration += chunkSeconds
            accumulatedSamples.append(contentsOf: resampled)
            if silenceDuration >= silenceToFlush {
                flushSegment()
            }
        }

        if Double(accumulatedSamples.count) / 16000.0 >= maxSegmentSeconds {
            flushSegment()
        }
    }

    private func flushSegment() {
        let segment = accumulatedSamples
        accumulatedSamples.removeAll(keepingCapacity: true)
        silenceDuration = 0
        if segment.count >= 12000 { // ≥ 0.75 s
            onSpeechSegment?(segment, Date())
        }
    }

    // MARK: - Stop

    public func stop() {
        guard isCapturing || aggDeviceID != 0 || tapID != 0 else { return }
        isCapturing = false
        if !accumulatedSamples.isEmpty { flushSegment() }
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
