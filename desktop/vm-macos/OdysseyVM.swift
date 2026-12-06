import AppKit
import Foundation
import Virtualization

final class AppDelegate: NSObject, NSApplicationDelegate, VZVirtualMachineDelegate {
    private var window: NSWindow!
    private var vmView: VZVirtualMachineView!
    private var virtualMachine: VZVirtualMachine!
    private let legacyUbuntuMode: Bool
    private let directBootMode: Bool
    private let installCutefishMode: Bool
    private let installMode: Bool
    private let liveIsoPath: String?

    init(
        legacyUbuntuMode: Bool,
        directBootMode: Bool,
        installCutefishMode: Bool,
        installMode: Bool,
        liveIsoPath: String? = nil
    ) {
        self.legacyUbuntuMode = legacyUbuntuMode
        self.directBootMode = directBootMode
        self.installCutefishMode = installCutefishMode
        self.installMode = installMode
        self.liveIsoPath = liveIsoPath
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let config = try buildConfiguration()
            try config.validate()

            virtualMachine = VZVirtualMachine(configuration: config)
            virtualMachine.delegate = self

            vmView = VZVirtualMachineView(frame: NSRect(x: 0, y: 0, width: 1280, height: 800))
            vmView.virtualMachine = virtualMachine
            vmView.capturesSystemKeys = true

            window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1280, height: 800),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.center()
            if liveIsoPath != nil {
                window.title = "Odyssey OS — Live ISO"
            } else if installCutefishMode {
                window.title = "Odyssey OS — Cutefish 1.0 Installer"
            } else if legacyUbuntuMode {
                window.title = installMode ? "Odyssey OS — Ubuntu Installer" : "Odyssey OS Legacy VM"
            } else {
                window.title = "Odyssey OS — Cutefish 1.0"
            }
            window.contentView = vmView
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)

            virtualMachine.start { result in
                switch result {
                case .success:
                    print("[odyssey-vm] VM started (host reachable at 192.168.64.1)")
                case .failure(let error):
                    fputs("[odyssey-vm] Failed to start VM: \(error)\n", stderr)
                    NSApp.terminate(nil)
                }
            }
        } catch {
            fputs("[odyssey-vm] Configuration error: \(error)\n", stderr)
            NSApp.terminate(nil)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }

    func guestDidStop(_ virtualMachine: VZVirtualMachine) {
        print("[odyssey-vm] Guest stopped.")
        NSApp.terminate(nil)
    }

    func virtualMachine(_ virtualMachine: VZVirtualMachine, didStopWithError error: Error) {
        fputs("[odyssey-vm] Stopped with error: \(error)\n", stderr)
        NSApp.terminate(nil)
    }

    private func buildConfiguration() throws -> VZVirtualMachineConfiguration {
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let buildDir = cwd.appendingPathComponent("build", isDirectory: true)
        try FileManager.default.createDirectory(at: buildDir, withIntermediateDirectories: true)

        let config = VZVirtualMachineConfiguration()
        config.platform = VZGenericPlatformConfiguration()
        let resources = resolveVMResources()
        config.cpuCount = resources.cpus
        config.memorySize = UInt64(resources.ramMB) * 1024 * 1024
        print("[odyssey-vm] Host: \(resources.hostRamGB) GiB RAM, \(resources.hostCPUs) CPUs -> VM: \(resources.ramMB) MiB RAM, \(resources.cpus) CPUs")

        let graphics = VZVirtioGraphicsDeviceConfiguration()
        graphics.scanouts = [VZVirtioGraphicsScanoutConfiguration(widthInPixels: 1440, heightInPixels: 900)]
        config.graphicsDevices = [graphics]

        config.keyboards = [VZUSBKeyboardConfiguration()]
        config.pointingDevices = [VZUSBScreenCoordinatePointingDeviceConfiguration()]
        config.entropyDevices = [VZVirtioEntropyDeviceConfiguration()]

        let net = VZVirtioNetworkDeviceConfiguration()
        net.macAddress = VZMACAddress(string: "52:54:00:4f:64:79")!
        net.attachment = VZNATNetworkDeviceAttachment()
        config.networkDevices = [net]

        let logName = liveIsoPath != nil ? "cutefish-live-console.log" : "vm-console.log"
        let logURL = buildDir.appendingPathComponent(logName)
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        let logHandle = try FileHandle(forWritingTo: logURL)
        let serial = VZVirtioConsoleDeviceSerialPortConfiguration()
        serial.attachment = VZFileHandleSerialPortAttachment(
            fileHandleForReading: nil,
            fileHandleForWriting: logHandle
        )
        config.serialPorts = [serial]

        // Share repository read-write into guest (mount -t virtiofs odyssey /mnt/odyssey)
        let sharedDir = VZSharedDirectory(url: cwd, readOnly: false)
        let share = VZSingleDirectoryShare(directory: sharedDir)
        let fsDevice = VZVirtioFileSystemDeviceConfiguration(tag: "odyssey")
        fsDevice.share = share
        config.directorySharingDevices = [fsDevice]

        if let isoPath = liveIsoPath {
            let isoURL = URL(fileURLWithPath: isoPath)
            guard FileManager.default.fileExists(atPath: isoURL.path) else {
                throw NSError(
                    domain: "OdysseyVM",
                    code: 3,
                    userInfo: [NSLocalizedDescriptionKey: "Missing live ISO at \(isoURL.path)"]
                )
            }
            let efi = VZEFIBootLoader()
            efi.variableStore = try VZEFIVariableStore(
                creatingVariableStoreAt: buildDir.appendingPathComponent("live-efi-vars.fd"),
                options: .allowOverwrite
            )
            config.bootLoader = efi
            let isoAttachment = try VZDiskImageStorageDeviceAttachment(url: isoURL, readOnly: true)
            config.storageDevices = [VZUSBMassStorageDeviceConfiguration(attachment: isoAttachment)]
            return config
        }

        if legacyUbuntuMode {
            let diskURL = buildDir.appendingPathComponent("odyssey-vm.img")
            let kernelURL = buildDir.appendingPathComponent("vmlinuz")
            let initrdURL = buildDir.appendingPathComponent("initrd")
            guard FileManager.default.fileExists(atPath: diskURL.path),
                  FileManager.default.fileExists(atPath: kernelURL.path),
                  FileManager.default.fileExists(atPath: initrdURL.path) else {
                throw NSError(
                    domain: "OdysseyVM",
                    code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "Missing legacy Ubuntu disk/kernel/initrd in \(buildDir.path)"]
                )
            }
            let bootLoader = VZLinuxBootLoader(kernelURL: kernelURL)
            bootLoader.initialRamdiskURL = initrdURL
            bootLoader.commandLine = "root=/dev/vda ro console=hvc0 ds=nocloud fsck.repair=yes"
            config.bootLoader = bootLoader
            let diskAttachment = try VZDiskImageStorageDeviceAttachment(
                url: diskURL,
                readOnly: false,
                cachingMode: .uncached,
                synchronizationMode: .full
            )
            config.storageDevices = [VZVirtioBlockDeviceConfiguration(attachment: diskAttachment)]
            return config
        }

        // Default: Persistent UEFI Debian 13 + Cutefish 1.0 disk
        let diskURL = buildDir.appendingPathComponent("odyssey-cutefish.img")
        guard FileManager.default.fileExists(atPath: diskURL.path) else {
            throw NSError(
                domain: "OdysseyVM",
                code: 4,
                userInfo: [NSLocalizedDescriptionKey: "Missing disk image at \(diskURL.path)"]
            )
        }

        let efiVarsURL = buildDir.appendingPathComponent("cutefish-efi-vars.fd")
        if directBootMode {
            let kernelURL = buildDir.appendingPathComponent("vmlinuz-16k")
            let initrdURL = buildDir.appendingPathComponent("initrd-16k")
            let bootLoader = VZLinuxBootLoader(kernelURL: kernelURL)
            bootLoader.initialRamdiskURL = initrdURL
            bootLoader.commandLine = "root=/dev/vda1 rw console=hvc0 arm64.nopauth arm64.nobti arm64.nosve arm64.nosme"
            config.bootLoader = bootLoader
        } else {
            let efi = VZEFIBootLoader()
            if FileManager.default.fileExists(atPath: efiVarsURL.path) {
                efi.variableStore = VZEFIVariableStore(url: efiVarsURL)
            } else {
                efi.variableStore = try VZEFIVariableStore(creatingVariableStoreAt: efiVarsURL, options: [])
            }
            config.bootLoader = efi
        }

        let diskAttachment = try VZDiskImageStorageDeviceAttachment(
            url: diskURL,
            readOnly: false,
            cachingMode: .automatic,
            synchronizationMode: .full
        )
        var storageDevices: [VZStorageDeviceConfiguration] = [
            VZVirtioBlockDeviceConfiguration(attachment: diskAttachment)
        ]

        if installCutefishMode {
            let cutefishIsoURL = buildDir.appendingPathComponent("cutefish-1.0-nightly-20261202-1600-arm64.iso")
            guard FileManager.default.fileExists(atPath: cutefishIsoURL.path) else {
                throw NSError(
                    domain: "OdysseyVM",
                    code: 5,
                    userInfo: [NSLocalizedDescriptionKey: "Missing Cutefish ISO at \(cutefishIsoURL.path)"]
                )
            }
            let isoAttachment = try VZDiskImageStorageDeviceAttachment(url: cutefishIsoURL, readOnly: true)
            storageDevices.append(VZUSBMassStorageDeviceConfiguration(attachment: isoAttachment))
        }

        let cidataURL = buildDir.appendingPathComponent("cutefish-cidata.iso")
        if FileManager.default.fileExists(atPath: cidataURL.path) {
            let cidataAttachment = try VZDiskImageStorageDeviceAttachment(url: cidataURL, readOnly: true)
            storageDevices.append(VZVirtioBlockDeviceConfiguration(attachment: cidataAttachment))
        }

        config.storageDevices = storageDevices
        return config
    }

    private func resolveVMResources() -> (cpus: Int, ramMB: Int, hostCPUs: Int, hostRamGB: Int) {
        let hostCPUs = ProcessInfo.processInfo.processorCount
        let hostRamGB = Int(ProcessInfo.processInfo.physicalMemory / (1024 * 1024 * 1024))

        var ramMB: Int
        var cpus: Int
        if hostRamGB <= 10 {
            ramMB = 2560
            cpus = min(4, hostCPUs)
        } else if hostRamGB <= 20 {
            ramMB = 4096
            cpus = min(6, max(4, hostCPUs / 2))
        } else if hostRamGB < 30 {
            ramMB = 6144
            cpus = min(6, max(4, hostCPUs / 2))
        } else {
            ramMB = 8192
            cpus = min(8, max(4, hostCPUs / 2))
        }

        if let rawRam = ProcessInfo.processInfo.environment["ODYSSEY_VM_RAM_MB"],
           let parsedRam = Int(rawRam), parsedRam > 0 {
            ramMB = parsedRam
        }
        if let rawCPUs = ProcessInfo.processInfo.environment["ODYSSEY_VM_CPUS"],
           let parsedCPUs = Int(rawCPUs), parsedCPUs > 0 {
            cpus = parsedCPUs
        }

        let minCPUs = VZVirtualMachineConfiguration.minimumAllowedCPUCount
        let maxCPUs = min(hostCPUs, VZVirtualMachineConfiguration.maximumAllowedCPUCount)
        cpus = min(maxCPUs, max(minCPUs, cpus))

        let minRamMB = Int(VZVirtualMachineConfiguration.minimumAllowedMemorySize / (1024 * 1024))
        let maxRamMB = Int(VZVirtualMachineConfiguration.maximumAllowedMemorySize / (1024 * 1024))
        ramMB = min(maxRamMB, max(minRamMB, ramMB))

        return (cpus: cpus, ramMB: ramMB, hostCPUs: hostCPUs, hostRamGB: hostRamGB)
    }
}

let legacyUbuntuMode = CommandLine.arguments.contains("--legacy-ubuntu")
let directBootMode = CommandLine.arguments.contains("--direct-boot")
let installCutefishMode = CommandLine.arguments.contains("--install-cutefish")
let installMode = CommandLine.arguments.contains("--install")
var liveIsoPath: String? = nil
if let idx = CommandLine.arguments.firstIndex(of: "--live-iso"), idx + 1 < CommandLine.arguments.count {
    liveIsoPath = CommandLine.arguments[idx + 1]
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppDelegate(
    legacyUbuntuMode: legacyUbuntuMode,
    directBootMode: directBootMode,
    installCutefishMode: installCutefishMode,
    installMode: installMode,
    liveIsoPath: liveIsoPath
)
app.delegate = delegate
app.run()
